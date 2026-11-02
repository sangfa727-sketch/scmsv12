# Shared Utilities RPC Security Review

**Date:** 2026-11-02  
**Scope:** Read-only review of live Supabase RPC definitions, execution ACLs, and selected frontend caller paths. This document records audit evidence only. No SQL writes, migrations, data-row reads, RPC invocations, or production changes were performed.

## Executive result

The reviewed utility RPCs are mostly `SECURITY DEFINER` and several are executable by both `anon` and `authenticated`. The common first-login enforcement gap remains: the inspected teacher-session utility functions do not reject `must_change_password=true`. Permission-helper-mediated operations still inherit the missing gate.

The review also identified several targeted hardening needs:
- Timetable CRUD uses school-scoped row predicates and timetable permissions, but direct session lookups omit role parity and first-login checks; mutation inputs have no visible bounds/allowlists.
- UI preference update validates only an active, unexpired session joined to an active teacher by teacher ID, then updates by teacher ID alone. It does not explicitly enforce teacher/session school and role parity.
- Student QR retrieval returns the QR token and additional student identity fields to callers with `students.view`; consider a distinct QR-token permission and minimize returned PII. QR regeneration requires `students.edit`.
- Parent communication queue creation validates school/class permission but accepts caller-supplied student name/class in the broadcast branch and has no visible type or message-size bound.
- Homework CRUD has meaningful school/class/subject permission checks and audit events, but lacks the shared first-login gate and field/date bounds; homework read accepts arbitrarily large positive `p_days_back`.
- Both `rpc_get_my_data` overloads are service-role-only, not public EXECUTE endpoints. Their definitions differ; one overload has an early-deny branch for several table names that makes subsequent branches unreachable. Caller reconciliation is still required.

## 1. Timetable RPC family

Inspected:
- `rpc_get_timetable(text)`
- `rpc_save_timetable(text,text,integer,time,text,text,text)`
- `rpc_update_timetable(text,bigint,text,integer,time,text,text,text)`
- `rpc_delete_timetable(text,bigint)`

All four are `SECURITY DEFINER`, with `anon`, `authenticated`, and `service_role` EXECUTE grants. None references `must_change_password`.

**Positive controls**
- Reads and mutations derive school ID from the session and constrain timetable rows by that school.
- Reads apply `timetable.view` through `private.web_has_permission`.
- Mutations apply `timetable.edit`; update checks both the old and new class permission when moving a row between classes.
- No caller-supplied school ID or teacher ID controls the target tenant.

**Findings**
- Session lookups join teachers by teacher ID and school ID but do not explicitly require `t.role=s.role`; the downstream permission helper does enforce session/teacher role parity before protected access. Normalize direct session validation anyway.
- No first-login gate exists in any of the four functions.
- Save/update accept day, period, start time, subject, and room without visible allowlists, positive period bounds, text-size limits, or duplicate-slot conflict handling.
- Update/delete first select the target row and then mutate by ID + school. Concurrent update/delete behavior and duplicate timetable slot constraints need disposable-database tests.
- No actor-attributed audit event is written by these inspected timetable mutations.

**Disposition:** Tenant scoping and permission checks are present; first-login, input validation, conflict serialization, and mutation audit require follow-up. No timetable rows were read or changed.

## 2. UI preferences — `rpc_set_my_ui_prefs`

- `SECURITY DEFINER`; EXECUTE granted to `anon`, `authenticated`, and `service_role`.
- Validates an unexpired session and active teacher, but joins by teacher ID only.
- Does not check session school against teacher school, session role against teacher role, active school, or `must_change_password`.
- Updates `teachers.ui_prefs` using `WHERE teacher_id=v_sess.teacher_id` without a school predicate.
- It allowlists sidebar module names and requires an array for `sidebar_modules`, which is a useful input constraint.
- The current patch handler only copies the recognized `sidebar_modules` field; unknown keys are ignored.

**Disposition:** Low-sensitivity preference write, but the identity boundary should still use the canonical web-session predicate and include school scope in the update. No teacher rows or preferences were read or changed.

## 3. Student QR token operations

Inspected:
- `rpc_get_or_create_student_qr(text,text)`
- `rpc_regenerate_student_qr(text,text)`

Both are `SECURITY DEFINER`, executable by `anon`, `authenticated`, and `service_role`; neither references `must_change_password`.

**Positive controls**
- Both validate unexpired web session, active teacher, and exact teacher/session school + role parity.
- Both scope the student update by the session school and require an active student.
- QR creation requires `students.view`; regeneration requires `students.edit`.
- Regeneration replaces the token with 20 random bytes encoded as hex.

**Finding**
- The QR retrieval response includes `qr_token`, student names, class/grade, gender, date of birth, photo URL, house, and home color. The caller path in `js/02C_api_students.js` invokes these RPCs using the web session. A general `students.view` grant may be broader than the intended ability to retrieve a bearer-like QR credential. Consider a dedicated `students.qr.view` permission, strict UI exposure, token rotation/revocation semantics, and a minimized response. The actual downstream QR verifier and token capabilities still need tracing before assigning exploitability.

**Disposition:** School/class authorization exists through the student permission helper, but QR-token sensitivity and first-login enforcement need explicit policy. No QR token or student row was accessed.

## 4. Parent link status — `rpc_get_student_parent_link_status`

- `SECURITY DEFINER`; EXECUTE granted to `anon`, `authenticated`, and `service_role`.
- Requires exactly one of web session token or native/TWA token; rejects both-present and both-absent cases.
- Web path validates active teacher, active school, exact school/role parity, and `students.view` student permission.
- Native path binds app session to teacher, school, Telegram ID, active teacher, and active school; teacher roles are restricted to allowed administrative roles or active class assignment.
- Student lookup is constrained by student ID + session school + active status.
- Returns parent Telegram ID and parent name only, rather than the full student record.
- Native frontend caller was traced in `js/02C_api_students.js`; `_nativeStudentRpc` injects the saved native session as `p_token`. The web caller supplies `p_session_token` and null `p_token`.
- Web first-login gate is absent. Native authorization uses the app-session model and is a separate trust path; do not apply teacher web first-login assumptions to it.

**Disposition:** Stronger-than-average tenant and class scoping, with a narrow response. Add the first-login gate to the teacher web branch and test native/web token confusion, expiry, class boundary, and same-school student mismatch. No parent Telegram IDs or student rows were read.

## 5. Parent communication queue

Inspected:
- `rpc_get_parent_comms(text,integer)`
- `rpc_send_parent_comm(text,text,text,text,text,text,date)`

Both are `SECURITY DEFINER`, executable by `anon`, `authenticated`, and `service_role`; neither references `must_change_password`.

**Positive controls**
- Reads constrain records by session school, cap lookback to 365 days, and require `communication.view` per class.
- Sending for a specific student resolves that student by ID + session school and checks `communication.send` against the student's actual class.
- Sending to a class checks `communication.send` for the supplied class and derives school/teacher from the session.
- New records are queued with the session teacher and school.

**Findings**
- Initial session lookups do not explicitly require teacher/session role parity; downstream permission helper checks parity for permission-mediated operations.
- Student-specific send stores caller-supplied `p_name_en` and `p_class` instead of canonical values from the resolved student row. Derive both from `v_student`.
- Broadcast/class send accepts caller-supplied class, name, and no student ID; ensure this branch is explicitly intended as class-wide communication and the UI does not misrepresent it as a student-specific communication.
- `p_type` is not allowlisted; `p_message_preview` has no visible length bound; date has no visible policy bound.
- This RPC inserts a queue record; it does not prove Telegram delivery. Delivery status must be derived from an outbox/worker event, not inferred from the queued state.
- No explicit actor-attributed audit event beyond the communication row itself was observed.

**Disposition:** Main tenant/class permission checks exist, but canonical identity fields, message/type/date validation, first-login enforcement, and delivery-state semantics need follow-up. No parent communication rows or contact details were read.

## 6. Homework RPC family

Inspected:
- `rpc_get_homework(text,integer)`
- `rpc_save_homework(text,text,text,text,text,text,text,date,date)`
- `rpc_update_homework(text,bigint,text,text,text,text,text,text,date)`
- `rpc_delete_homework(text,bigint)`

All four are `SECURITY DEFINER`, executable by `anon`, `authenticated`, and `service_role`; none references `must_change_password`.

**Positive controls**
- All functions validate active teacher and exact session school/role parity.
- Reads filter by session school and apply `homework.view` per class/subject.
- Create/update/delete apply corresponding class/subject permissions and constrain target rows by session school.
- Create/update/delete write actor-attributed audit events.
- Update validates permission on both the existing and new class/subject scope.

**Findings**
- `rpc_get_homework` clamps negative `p_days_back` to zero but has no upper bound, permitting unnecessarily large historical reads within the school/class permissions. Apply a documented maximum.
- Create/update do not visibly bound description, page references, type, subject/class strings, or date ranges. Add allowlists/bounds consistent with UI contracts.
- Subject resolution is by same-school active subject name/code; confirm duplicate name/code constraints and deterministic canonical subject ID.
- No explicit first-login gate exists.
- No concurrency or duplicate-homework behavior was tested.

**Disposition:** Permission and tenant boundaries are comparatively strong; first-login, bounded reads, input validation, and idempotency/concurrency tests remain. No homework rows were read or changed.

## 7. Legacy `rpc_get_my_data` overloads

Inspected signatures:
- `rpc_get_my_data(text,text)`
- `rpc_get_my_data(text,text,integer)`

Both are `SECURITY DEFINER`, with EXECUTE limited to `postgres` and `service_role`; neither `anon` nor `authenticated` can execute them directly. They are therefore not public RPC endpoints under the inspected ACLs.

**Definition differences**
- The two-argument overload only implements the `students` table branch, applying `students.view` and per-class `web_has_student_class_permission`.
- The three-argument overload has an early-deny condition for `attendance`, `homework_log`, `daily_reports`, `incidents`, `parent_comms`, `timetable`, `subjects`, and `terms`; subsequent branches for those same table names are unreachable.
- Its `students` branch filters only by session school and active status, without the per-class helper used by the two-argument overload.
- The three-argument overload accepts `p_days_back` and computes a date lower bound but the early-deny list prevents the listed date-bounded branches from being reached.
- Neither overload checks teacher/session role parity in its initial session lookup; the two-argument student branch later uses the permission helper. The three-argument students branch does not.

**Required next step:** Trace all server-side service-role callers and remove/retire unused legacy overloads only after confirming there are no production consumers. If retained, enforce one canonical school/role/class authorization contract. Do not widen EXECUTE ACLs.

## Cross-cutting status and evidence limits

- The teacher web-session utility functions in this review do not enforce `must_change_password=false`; the broader first-login gate gap is confirmed by the earlier audit sections.
- Several RPCs are public EXECUTE because `anon` and `authenticated` are explicitly granted; this is not automatically a vulnerability where the body enforces a valid opaque session and permissions. Review the actual authorization body, not ACL alone.
- The frontend caller trace was confirmed for QR retrieval/regeneration and web/native parent-link status in `js/02C_api_students.js`. The native helper injects the saved native token into `p_token`.
- Homework and parent communication frontend/service-role caller inventory is not complete.
- All findings are static source/ACL observations. No runtime cross-school tests, first-login bypass tests, concurrency tests, token replay tests, or UI tests were run.
- No student/parent data rows, photos, QR tokens, Telegram IDs, or communication records were accessed.
- No production RPC was invoked; no migration, code change, Edge Function change, bucket change, n8n workflow change, PR, or merge was performed.
