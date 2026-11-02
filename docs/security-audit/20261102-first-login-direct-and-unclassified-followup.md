# SCMS v12 Production Security Audit — 2026-11-02 Follow-up

## Scope and evidence boundary

- Repository: `sangfa727-sketch/scmsv12`
- Live Supabase project: `rszgbryucqwmrdbsgwbb`
- Mode: read-only source/catalog audit.
- This note supplements `PRODUCTION-SECURITY-AUDIT-CHECKPOINT-20261101.md`; it does not replace the living checkpoint.
- Exact live `pg_get_functiondef`, `pg_proc.proacl`, information_schema columns and index definitions were inspected.
- No business RPC was invoked with a real session/card/QR token. No user/student/parent rows were read or changed. No test, migration, deployment, Storage, Edge Function, n8n or application-code change was made.

## 1. Direct teacher-web endpoint follow-up

### School configuration / branding

| RPC | Session identity | Role / target scope | First-login |
|---|---|---|---|
| `rpc_set_school_branding` | expiry + active teacher + teacher/session school and role parity | admin/super_admin; writes only session school | no caller gate |
| `rpc_update_school_config_web` | expiry + active teacher + teacher/session school and role parity | admin/super_admin; allowlists classes, grades, subjects, logo, cover; writes only session school | no caller gate |
| `rpc_set_school_logo` | expiry + active teacher; no direct teacher/session school or role parity | admin role read from session; writes session school | no caller gate |
| `rpc_set_school_cover` | expiry + active teacher; no direct teacher/session school or role parity | admin role read from session; writes session school | no caller gate |

Interpretation:
- `rpc_set_school_logo` and `rpc_set_school_cover` are weaker than the newer branding/config RPCs: their session lookup joins teacher by teacher_id only and does not compare `s.school_id=t.school_id` or `s.role=t.role`.
- Writes remain constrained to `s.school_id`; no cross-school mutation was demonstrated. The existing identity-change session-revocation trigger may mitigate stale sessions, but runtime proof is still required.
- All four functions are SECURITY DEFINER and their ACL includes anon/authenticated/service_role EXECUTE; session token and in-body authorization are the trust boundary.
- All four omit caller `must_change_password=false`. Admin role does not exempt an account from the forced-reset policy.

### Teacher self-profile / preferences

- `rpc_set_teacher_photo`: checks session expiry, active teacher and teacher_id + school_id binding; updates only the caller's own teacher row in the session school. It does not compare session role to teacher role and does not check first-login state.
- `rpc_set_my_ui_prefs`: checks expiry and active teacher, but joins teacher by teacher_id only; it does not compare school/role parity and does not check first-login state. Its update is self-only and its JSON patch is allowlisted to sidebar modules. This reduces scope but does not satisfy the default fail-closed first-login policy.
- Both are SECURITY DEFINER with anon/authenticated/service_role EXECUTE. Runtime stale-session and first-login tests remain NOT TESTED.

### Legacy Staff Chat

- `rpc_get_chat_messages`: exact teacher/session school + role parity, expiry and active status; accepts only the fixed `staff` channel; reads only the session school's staff messages; clamps limit to 1–200.
- `rpc_send_chat_message`: same session/teacher parity and active/expiry checks; fixed `staff` channel; validates non-empty text up to 4000 chars; inserts actor and school from the session.
- Both are SECURITY DEFINER and grant anon/authenticated/service_role EXECUTE. Neither checks `must_change_password` or explicit `communication.view/send` permission.
- No cross-school data path was identified in the exact bodies. Whether all active staff should have school-wide Staff Chat access despite permission overrides is a product-policy decision. Rate/flood behavior remains NOT TESTED.

## 2. Public / parent / service-role signature classification

A separate read-only inventory enumerated 23 signatures under a broader predicate; it includes `rpc_ai_registry_lookup`, which belongs to the AI registry/lifecycle category, not the unresolved bucket. This predicate is not identical to the checkpoint's mutually exclusive 24-signature classification, so counts must not be merged. The exact signatures inspected in this batch are classified below.

### Parent-session boundary — keep separate from teacher-web first-login

- `rpc_parent_get_dashboard(p_session_token)`: parent_sessions token + expiry; verifies student_id + school_id and active student/school before returning student-scoped dashboard data.
- `rpc_parent_submit_leave_request(...)`: validates live parent session, active student and active school; inserts leave request using student/school/class derived from the session, not caller-supplied student identifiers.
- `rpc_parent_logout(p_session_token)`: idempotently deletes only the supplied parent session token; unknown/revoked token returns success.
- `rpc_parent_google_login(...)`: service_role-only. Validates QR token, active student/school and exact parent email match; creates a 32-byte random parent session token. It must be called only from a trusted server-side path.
- `parent_sessions` has 32-byte random token default and 90-day expiry. Parent/mobile remains a separate authentication boundary and must not inherit teacher-web password gating.

### Public QR resolver — bearer-token privacy boundary

- `rpc_qr_resolve(p_qr_token)` is SECURITY DEFINER and callable by anon/authenticated/service_role.
- It requires a non-empty QR token and an Active student, then returns only student_id, name_en/name_local, class, photo_url and school_name.
- The student QR issuance functions inspected use 20 random bytes (160 bits); teacher-web issuance/rotation routes through `private.web_has_student_permission`, and regeneration replaces the prior token.
- The resolver treats the QR token as a bearer capability. It does not require a parent session, does not check school status, and has no token expiry check in the resolver. This is not by itself proof of exploitability given the high-entropy token and intended QR workflow, but it requires a privacy/product decision on whether a printed QR should disclose student name/class/photo and whether revocation/expiry must be explicit.
- No QR token was used and no student data was retrieved during this audit.

### Teacher ID-card login — auth exception with rate-limit candidate

- `rpc_teacher_card_login_start(p_token)` is SECURITY DEFINER and callable by anon/authenticated/service_role. It hashes the supplied card token with SHA-256, requires a non-revoked/unexpired card, verifies the teacher exists in the same school and is active with an email, then issues a 32-byte random challenge. Only the challenge hash is stored; the challenge expires in two minutes.
- `teacher_card_login_challenges.challenge_hash` is unique; challenge rows include card_id, teacher_id, school_id, expires_at and consumed_at. No attempt counter/lockout column was found.
- `rpc_teacher_web_login(p_challenge,p_password,p_device_ua)` locks the challenge row `FOR UPDATE`, checks expiry/consumed state, validates the same-school active teacher and password hash, consumes the challenge only after successful password verification, then creates a 32-byte random app_web_session and returns `must_change_password`.
- The teacher-card login function body contains no failed-password attempt counter or rate-limit call. Because a failed password does not consume the challenge, repeated guesses may be possible during the two-minute challenge window. This is a CANDIDATE requiring review of the API/Edge Function gateway, upstream rate limits and runtime behavior; it is not a confirmed system-wide brute-force vulnerability.
- First-login policy still applies: the card login returns the flag, and all subsequent teacher-web business operations must be blocked until password change.

### Service-role-only privileged operations — trusted caller boundary required

The exact ACLs inspected for the following signatures include service_role and do not include anon/authenticated:

- `rpc_approve_school(p_school_id)`: changes arbitrary supplied school to active and inserts/updates the admin teacher using the school's pending admin details. The ON CONFLICT path can update an existing teacher's school and role. This is privileged provisioning logic; safety depends on the service-role caller validating the intended school and approval authority.
- `rpc_reject_school(p_school_id,p_reason)`: changes arbitrary supplied school to rejected. Also requires trusted caller authorization.
- Two legacy `rpc_save_attendance` overloads accept caller-supplied school/teacher identifiers and perform delete/insert or upsert without teacher-session/permission checks. The newer `rpc_save_attendance(p_session_token,...)` overload validates session identity and calls `web_has_permission('attendance.edit')`. Legacy overloads are safe only if their service-role caller is trusted and cannot be reached from an untrusted client.
- `rpc_update_school_config(p_school_id,p_patch)`, `rpc_seed_default_config(p_school_id)`, `rpc_get_school_config(p_school_id)`, `rpc_get_current_term(p_school_id)`, `rpc_generate_school_id()`, and the `rpc_new_student_id` overloads are service_role-only/internal utility paths in the inspected ACL. Their callers must remain server-side.
- `rpc_parent_login_rate_limit` is service_role-only; it validates hash/threshold parameters and updates the private rate-limit table. Its effectiveness depends on the trusted parent-login caller invoking it consistently before credential checks.
- Service-role-only ACL is a strong boundary only while the service_role secret remains server-side. No service-role key exposure or untrusted caller path was demonstrated in this batch.

### Public website endpoints

- `rpc_school_website_get_published(p_hostname)` is anon/authenticated callable and returns content only for an active website site/hostname; it is an intentional public read path.
- `rpc_website_admission_submit(...)` is service_role-only in the inspected ACL, despite its public-facing purpose; expected public access must be mediated by a trusted Edge/API gateway. It validates hostname, input lengths/formats, a 64-hex identity hash, idempotency key, rate limits to five requests per 15 minutes per school+identity hash and inserts a pending application.
- `rpc_school_website_normalize_draft` is SECURITY INVOKER and service_role-only; pure normalization helper.
- `rpc_website_site_origin_allowed` is service_role-only in the inspected ACL.
- Do not classify public website content or parent portal operations as teacher-web business RPCs solely from their names.

## 3. Updated findings and test priorities

1. **Confirmed static first-login gap remains broad:** shared permission helpers, direct teacher-web endpoints, Chat, Admin/config, profile/preferences, Telegram and full bootstrap paths omit caller first-login enforcement unless an endpoint is an explicit exception. No runtime exploit has been demonstrated.
2. **Parity hardening:** prioritize `rpc_set_school_logo`, `rpc_set_school_cover`, `rpc_set_my_ui_prefs` and `rpc_get_monthly_summary` for exact stale-session tests. `rpc_set_teacher_photo` at least binds teacher_id + school_id but should also be included in first-login tests.
3. **Auth throttling candidate:** test repeated invalid passwords against a single unexpired teacher-card challenge; inspect API/Edge gateway rate limits before classifying severity.
4. **Service-role trust boundaries:** trace all callers for school approval/rejection, legacy attendance overloads, school config helpers, parent login rate-limit and website admission submission. Never expose service_role credentials to browser code.
5. **QR privacy:** confirm intended disclosure for a scanned student QR and define revocation/expiry expectations; test token rotation invalidates old QR values.
6. **Staff Chat policy:** decide whether school-wide access is intentional or permission overrides must govern reads/sends; then add runtime tests and rate/flood controls if required.

## 4. Verification status

- Exact live definitions inspected in this batch: YES.
- Catalog ACL and relevant table index/column inventory inspected: YES.
- Runtime auth, brute-force, QR, parent, cross-school or service-role caller tests: NOT TESTED.
- Test files added/run: NO.
- Application code or database changes: NONE.
- Production migration/deploy/Storage/Edge Function/n8n changes: NONE.
- CI Green for checkpoint branch: NOT VERIFIED.
- PR created or merged: NO.

## Next action

Continue with a complete per-signature reconciliation of the remaining 24 unclassified signatures and trace trusted server-side callers for service-role-only functions. Then complete the remaining direct-session RPC body review and build a disposable, production-faithful FL-01–FL-14 runtime test fixture. Keep all work read-only until implementation is separately authorized.
