# Shared Utilities Follow-up: Student, Leave, Parent Events, Branding, Telegram

**Date:** 2026-11-02  
**Scope:** Read-only inspection of live Supabase public function definitions, ACLs, table constraints/policies, and available frontend caller references. No RPC was invoked, no data rows were read, and no production changes were made.

## Executive summary

This follow-up covered student lookup/history, teacher leave approval, parent-submitted leave, parent portal event creation/deletion, school branding/configuration, and Telegram account linking.

Highest-priority static findings:
1. **Leave approval can partially commit:** `rpc_decide_leave_request` updates the request to Approved before checking that the same-school student exists. If the student lookup fails, the function returns a JSON error rather than raising an exception; the earlier update is not automatically rolled back. The request can therefore remain Approved without attendance being marked.
2. **Leave approval can overwrite existing attendance:** the approval loop uses `ON CONFLICT (date, student_id) DO UPDATE` and changes the existing row to Leave without checking its school or preserving an existing Present/Absent/other status. The unique constraint is `(date, student_id)`, not a school-composite key.
3. **Leave approval is race-prone:** it checks Pending, then updates without `FOR UPDATE` or a conditional `WHERE status='Pending'` guard. Concurrent approvals/rejections can race; an approval may duplicate attendance work or overwrite the other decision.
4. **Parent portal event class mismatch:** event creation accepts both a student ID and a caller-supplied class. If a student is supplied, it uses `coalesce(caller_class, student.class)`; a caller can potentially attach a student-specific event to a different class they are authorized to message. Derive class from the student and reject mismatches.
5. **Teacher Telegram link functions are service-role-only but have weak internal identity/state validation:** they do not validate active teacher, school/role parity, or connect-token lifecycle/status. Do not call this a public exposure under the observed ACL; trace trusted service-role callers before deciding impact.

All teacher web-session functions in this scope omit the shared `must_change_password=false` gate. This includes student lookup/history, leave approval/listing, parent events, and branding/config web writes.

## 1. Student lookup — `rpc_get_student_by_id(text,text)`

- `SECURITY DEFINER`; `anon` and `authenticated` EXECUTE are granted.
- Calls `private.web_has_student_permission(session,'students.view',student_id)` before data lookup.
- Then reads session teacher/school, but its second session query joins teacher by teacher ID only and does not repeat exact school/role parity. The preceding helper currently enforces those invariants, so this is a redundant weaker lookup rather than an independently proven bypass.
- Student lookup is constrained by `student_id` + session school.
- Response is explicitly shaped and does not return parent contact fields, although it returns names, class/grade, gender, DOB, status, photo URL, and house metadata.
- No first-login gate is present.

**Follow-up:** Reuse one canonical validated session context rather than re-querying with weaker predicates. Keep the response allowlist and verify that DOB/photo fields are necessary for every `students.view` consumer. No student row was read.

## 2. Student history — `rpc_get_student_history(text,text,integer)`

- `SECURITY DEFINER`; `anon` and `authenticated` EXECUTE are granted.
- Calls `web_has_student_permission(...,'students.view',...)` before selecting audit history.
- Caps `p_limit` to 1–100.
- Confirms the student belongs to the session school.
- Returns audit metadata only: id, timestamp, source, actor, action; it does not return arbitrary audit payload contents.
- Its subsequent session query joins teachers only by teacher ID and omits explicit school/role parity, but the preceding permission helper validates the session/teacher boundary.
- No first-login gate is present.
- History query filters by `audit_log.school_id` and `payload->>'student_id'`. Events whose student ID is stored in a different payload shape will be omitted; confirm all relevant audit writers use this exact top-level key.

**Follow-up:** Use canonical session context, retain strict limit, and test history completeness against synthetic audit fixtures. No audit rows were read.

## 3. Teacher leave request list — `rpc_get_leave_requests(text,text)`

- `SECURITY DEFINER`; `anon` and `authenticated` EXECUTE are granted.
- Validates unexpired session and exact teacher/session school + role parity.
- Joins student by both student ID and school ID; filters requests by session school.
- Admin/super_admin bypasses per-class `leave.view`; other roles require class permission.
- `p_status` is accepted as an arbitrary string, so invalid filters simply return no matching rows rather than being rejected.
- No first-login gate is present.
- No pagination or explicit maximum row count is visible; a school-wide admin can retrieve all matching leave requests in one response.

**Follow-up:** Add bounded pagination, status allowlist, and shared first-login gate. Confirm the admin bypass is intended for all school leave records.

## 4. Teacher leave decision — `rpc_decide_leave_request(text,bigint,text,text)`

- `SECURITY DEFINER`; `anon` and `authenticated` EXECUTE are granted.
- Validates active teacher and exact school/role parity.
- Decision allowlist is exactly Approved/Rejected.
- Reads request by ID + session school; requires `leave.approve` for the request class.
- Writes actor, timestamp, status and audit event.
- No first-login gate is present.

**Critical transaction/state findings**
- Reads Pending state without row lock; then updates by ID + school but does not include `status='Pending'` in the update predicate and does not check update row count. Concurrent decision requests can both pass the Pending check.
- On approval, it updates request status before resolving the same-school student. If student lookup fails, it returns `{ok:false}` rather than raising an exception. A JSON return does not roll back the prior update; the request may remain Approved without attendance rows.
- It loops every date from start to end with no visible maximum range. A very long request can cause excessive transaction work.
- For each date, it uses `ON CONFLICT (date, student_id) DO UPDATE` and unconditionally sets status to L. This can overwrite existing attendance (e.g. Present/Absent) and does not constrain the conflicting row by school.
- The live unique constraint is `attendance_date_student_id_key UNIQUE(date, student_id)`. The attendance table has separate school/student FKs, not a composite school+student FK. Tenant uniqueness/integrity should be enforced at schema level.
- No explicit date-order or maximum duration check is present in this decision function; it relies on stored request data.
- The audit event is written after the attendance loop, but no explicit audit records are written for each changed attendance date.

**Required design:** Lock the leave request row; validate status and student before changing request; enforce maximum days; make the decision update conditional and verify exactly one row; define a conflict policy that does not silently overwrite attendance; enforce school-aware constraints and atomicity; record before/after attendance changes. Verify with concurrent synthetic transactions in a disposable database.

No leave request or attendance rows were read or changed.

## 5. Parent-submitted leave — `rpc_parent_submit_leave_request(text,date,date,text)`

- `SECURITY DEFINER`; `anon` and `authenticated` EXECUTE are granted.
- Uses a parent session token, not teacher web session; joins parent session to exact student ID + school ID and requires active student and active school.
- Validates date order and caps reason length to 1,000 characters.
- Derives student ID, school ID and class from the authenticated parent session/student relationship; caller cannot choose a different student or school.
- Updates parent session last-seen and creates a Pending leave request.
- No maximum date-span check or duplicate/pending-request guard is visible.
- Parent portal path is distinct from the teacher first-login gate; do not conflate these authentication models.

**Follow-up:** Add maximum date span, overlap/duplicate policy, and idempotency/concurrency control. Confirm parent-session rate limiting and request audit/notification delivery are handled by the caller or a trusted outbox. No parent session or leave row was read.

## 6. Parent portal events

Inspected:
- `rpc_parent_portal_event_create(text,text,text,text,text,text,timestamptz,timestamptz)`
- `rpc_parent_portal_event_delete(text,bigint)`

Both are `SECURITY DEFINER`, executable by `anon` and `authenticated`; neither includes first-login enforcement.

**Create positive controls**
- Session teacher and school are resolved from the session and teacher school.
- If a student ID is supplied, student lookup is constrained by session school.
- Requires `communication.send` for the selected class.
- Requires non-empty title and start timestamp.
- Stores session school and actor teacher; marks event published.

**Create findings**
- Direct session lookup omits explicit teacher/session role parity, though the downstream permission helper checks it.
- When a student ID is supplied, caller class takes precedence over the student's actual class. A teacher authorized for class A could potentially create a student-specific event for a class B student while labeling it class A. Derive class from the student and reject conflicting caller class.
- No title/description size bounds, event-type allowlist, end-after-start validation, or time horizon bounds are visible.
- Uses `communication.send` but immediately sets `is_published=true`; verify that send permission is intended to authorize publishing parent-facing events, rather than requiring a separate communication/announcement publish permission.
- No explicit mutation audit event is written.

**Delete findings**
- Scopes target by event ID + session school.
- Requires `communication.manage` for the event class.
- Direct session lookup omits role parity; permission helper checks later.
- No explicit mutation audit event or soft-delete/history retention is visible.

**Disposition:** Add first-login gate, canonical session validation, class/student consistency, event validation, publish permission parity, and audit trail. No parent portal event rows were read.

## 7. School branding/configuration

Inspected:
- `rpc_set_school_branding(text,jsonb)`
- `rpc_update_school_config_web(text,jsonb)`
- `rpc_get_school_config(text)`
- `rpc_update_school_config(text,jsonb)`

**Web writes**
- Branding and web config update are `SECURITY DEFINER`, executable by `anon` and `authenticated`.
- Both validate unexpired session, active teacher, school parity, role parity, and admin/super_admin role.
- Both use a field allowlist before merging into the school's config JSON.
- Branding allows only `school_logo` and `school_cover`.
- General web config allows only `classes`, `grades`, `subjects`, `school_logo`, and `school_cover`.
- Both omit first-login gate.
- URL/value validation is not visible in these RPCs; ensure the caller/Edge Function enforces approved bucket, object path, and content type. The prior storage audit already identified public student-photo exposure and deployed Edge Function drift; do not treat branding URLs as proof of private media.
- General config response returns the full school row via `row_to_json(v_row)`, which may expose more columns than the caller needs. Return only an explicit safe config projection.

**Service-role functions**
- `rpc_get_school_config(text)` and `rpc_update_school_config(text,jsonb)` are `SECURITY DEFINER` but EXECUTE is limited to postgres/service_role, not anon/authenticated.
- `rpc_update_school_config` accepts arbitrary caller-supplied school ID and arbitrary JSON patch. This is acceptable only behind a trusted service-role caller that independently authorizes the platform/school operation and constrains the patch. Trace all callers before changing it.
- `rpc_get_school_config` is also service-role-only and accepts a school ID; trace callers and ensure no sensitive config is passed into untrusted clients.

**Disposition:** Web role/school checks and key allowlists are positive controls; add first-login, URL validation, explicit response projection, and caller trace for service-role endpoints. No school configuration rows were read or changed.

## 8. Telegram teacher account linking

Inspected:
- `rpc_telegram_connect_start(text)`
- `rpc_telegram_connect_finish(text,text)`
- `rpc_telegram_disconnect(text)`

All three are `SECURITY DEFINER`; observed EXECUTE grants are postgres/service_role only. Neither `anon` nor `authenticated` can invoke them directly under current ACLs.

**Static behavior**
- Start validates only that a web session token exists and is unexpired, then inserts a random 16-byte hex token into `app_sessions` with status `pending_connect`; returns connect token and teacher ID.
- Finish validates only the web session token expiry, loads an `app_sessions` row by connect token, and requires non-null Telegram ID. It does not check the token's status, expiry, intended teacher binding, or lock the token row.
- Finish rejects a Telegram ID already linked to a different teacher, then updates the current teacher by teacher ID. It does not revalidate active teacher, school/role parity, or active school.
- Disconnect validates only session token expiry and sets `teachers.telegram_id=NULL` by teacher ID; it does not revalidate active teacher, school/role parity, or active school.
- No first-login gate is present.
- There is no explicit one-time consumption/cleanup of the connect token in the inspected finish function.
- The duplicate Telegram-account check and teacher update are not visibly serialized; concurrent finishes could race unless a database unique constraint exists.

**Risk classification:** Not a public EXECUTE vulnerability under the observed ACL. These are privileged service-role entry points with insufficient internal invariant enforcement if a caller is buggy or compromised. Their actual exposure depends on the trusted Edge Function/automation caller and service-role credential boundary.

**Required caller trace:** Identify the exact Edge Function/backend caller, validate caller authorization and teacher/session ownership, require `pending_connect` state and short expiry, bind the connect token to the initiating teacher, lock and atomically consume it, verify active teacher + school/role parity, and enforce a unique Telegram ID constraint. Disconnect should use the same canonical teacher session validator.

No Telegram account IDs, tokens, teacher rows, or session rows were read.

## 9. ACL and evidence summary

| Function family | SECURITY DEFINER | anon/authenticated EXECUTE | Main finding |
|---|---:|---:|---|
| Student lookup/history | Yes | Yes | Permission helper; no first-login |
| Leave list/decision | Yes | Yes | Decision race + attendance overwrite/partial commit |
| Parent leave submit | Yes | Yes | Parent-token scope; no maximum date span |
| Parent portal event create/delete | Yes | Yes | Student/class mismatch + weak input validation |
| Branding/config web writes | Yes | Yes | Admin/school checks; no first-login |
| School config service RPCs | Yes | No | Trusted caller must enforce scope |
| Telegram connect/disconnect | Yes | No | Service-role only; internal token/session invariants incomplete |

The `attendance` table's observed unique constraint is `UNIQUE(date, student_id)`; its observed foreign keys to school and student are separate. The policy inventory returned service-role-only ALL policies for attendance. RLS is enabled on all three tables. Neither anon nor authenticated has direct SELECT/INSERT grants on leave_requests, parent_portal_events, or attendance. The policy inventory showed service_role-only ALL policies for attendance and no policies for leave_requests or parent_portal_events. This means the inspected anon/auth direct-table path is denied by grants/RLS; the SECURITY DEFINER RPCs remain the intended access path. Confirm service-role callers remain narrowly controlled.

## 10. Evidence limitations / next actions

- Static live database definition/ACL inspection only; no runtime tests.
- No frontend callers were conclusively mapped for leave, parent events, branding, Telegram, or service-role school config functions in this pass.
- GitHub code search did not return matching snippets for the exact RPC names; caller trace remains open.
- No production rows, student/parent details, photos, Telegram IDs, tokens, or audit records were accessed.
- No RPC was invoked; no migration, SQL write, code change, Edge Function change, workflow publish, PR, or merge occurred.

**Next audit tasks**
1. Trace exact Edge Function/backend callers for Telegram and school-config service-role RPCs.
2. Trace frontend callers for leave and parent portal events; reconcile UI permission model with RPCs.
3. Inspect leave/attendance trigger behavior and all attendance writers before designing a safe conflict policy.
4. Verify RLS enabled state and grants for leave_requests and parent_portal_events.
5. Continue remaining unclassified public RPC candidates and service-role caller reconciliation.
6. Build disposable-database concurrency and tenant-isolation tests before proposing remediation.
