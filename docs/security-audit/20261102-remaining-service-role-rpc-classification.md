# SCMS v12 — Remaining Service-role RPC Classification (2026-11-02)

## Scope

Read-only inspection of live public RPC signatures, definitions and EXECUTE ACLs in Supabase project `rszgbryucqwmrdbsgwbb`, plus GitHub SCMS and n8n source references. No RPC was invoked.

## 1. Telegram / legacy app-session RPCs

### `rpc_app_login_bind(p_token,p_telegram_id)`
- SECURITY DEFINER; EXECUTE service_role only.
- Resolves teacher by Telegram ID and requires teacher status active.
- Creates/updates `app_sessions` linked row and binds supplied token to teacher, Telegram ID and school.
- Does not check joined school status even though it selects `school_status`; the selected value is not used.
- Caller must be a trusted Telegram bot/backend. No current caller was found in the inspected SCMS source or connected live n8n inventory.
- Classification: legacy privileged session-creation boundary; no verified current caller. Do not expose through browser or generic AI dispatcher.

### `rpc_app_session_poll(p_token)`
- SECURITY DEFINER; EXECUTE service_role only.
- Requires token length >=16 and status linked, then returns the session token and identity details.
- No token expiry or teacher/school revalidation is performed in this function.
- Caller must be trusted bot/backend; no current caller was found in inspected source/live n8n.
- Classification: privileged session-token retrieval; stale/legacy contract requiring retirement or explicit trusted caller review.

### `rpc_app_set_student_photo(p_token,p_student_id,p_photo_url)`
- SECURITY DEFINER; EXECUTE service_role only.
- Stronger checks than the legacy bind/poll path: linked app session; teacher and session teacher/school/Telegram identity match; active teacher and school; role allowlist (admin, super_admin, school_coordinator, administrative_assistant); same-school student target; path restricted to exact school/student UUID image path; audit log.
- Still accepts a public Storage URL under `student-photos`, which is currently a public bucket. Its object path validation does not make the underlying object private.
- No current caller was found in inspected SCMS source/live n8n. Treat as a legacy Telegram/bot-only path until caller ownership is established.

## 2. Legacy bootstrap and chat insert

### `rpc_bootstrap(p_school_id,p_telegram_id)`
- SECURITY DEFINER; EXECUTE service_role only.
- Authenticates by Telegram ID rather than a short-lived, session-bound token.
- Normal teacher branch accepts caller-supplied school ID and reads broad school data for that school without proving it equals the teacher's school.
- Dev branch returns all schools and pending school/teacher records to a teacher whose role is exactly `Dev`.
- This is a high-impact legacy privileged API if any untrusted caller can reach it. Service-role-only ACL is its only outer access boundary; it has no internal session or school binding.
- The migration `20261017182335_disable_native_twa_and_telegram_entrypoints.sql` was previously inspected and disables legacy native/TWA/Telegram entrypoints. Current connected Production Core does not call `rpc_bootstrap`. No active caller was identified.
- Classification: privileged legacy bootstrap; keep inaccessible and excluded from AI. Confirm all legacy endpoints/clients are retired before considering removal.

### `rpc_chat_send(p_school_id,p_channel,p_teacher_id,p_teacher_name,p_text)`
- SECURITY DEFINER; EXECUTE service_role only.
- Directly inserts caller-supplied school, teacher, channel and text; no session, tenant, membership or permission checks inside function.
- Current active Production Core uses session-bound chat read and canonical authorized RPC dispatch, not this direct insert. No current trusted caller was identified.
- Classification: unsafe as a generic exposed action; retain only if a verified trusted backend needs it, otherwise retire after dependency proof.

## 3. Generic read RPCs

### `rpc_get_my_data(p_session_token,p_table)`
- SECURITY DEFINER; EXECUTE service_role only.
- First overload checks expiry and active teacher, but joins teacher by teacher_id only and lacks exact school/role parity. Students path uses shared permission helpers (which currently omit first-login gate) and school-scoped data.
- Second overload checks teacher/session school parity and expiry, but also omits role parity and first-login gate. It denies several tables early, then contains later branches for those same tables which are unreachable due to the earlier denial. This is a contract/maintenance inconsistency.
- Neither overload was found in the current active n8n graph or inspected frontend source.
- Classification: legacy service-only session-token read endpoint; not a current browser contract. Do not enable or add to AI registry without overload-specific redesign and tests.

## 4. Other service-only functions

- `rpc_school_website_normalize_draft(p_content)`: immutable, non-SECURITY DEFINER JSON normalizer; service_role-only ACL. No direct data access; low-risk helper, but no current caller was verified.
- `rpc_new_student_id()` and `rpc_new_student_id(p_school_id)`: non-SECURITY DEFINER, service_role-only ID generation helpers. No current caller verified. Ensure generation uniqueness is handled by the canonical database sequence/constraint rather than treating generated IDs as authorization.
- `rpc_generate_school_id()`, `rpc_get_school_config`, `rpc_get_current_term`, `rpc_seed_default_config`, `rpc_update_school_config`: legacy privileged helpers already classified in the service-role caller trace; no current trusted caller verified.
- `rpc_approve_school` and `rpc_reject_school`: privileged state transitions already classified; no current trusted caller found.
- `rpc_google_login`: trusted caller is live `google-login` Edge Function; deployed slug exists in Supabase but is absent from repository Edge Function tree. Source recovery/source control is a separate deployment-integrity requirement.
- `rpc_parent_google_login` and `rpc_parent_login_rate_limit`: trusted caller is live `parent-google-login` Edge Function; rate-limit failure is fail-closed.
- `rpc_authorize_student_photo_read/upload` and `rpc_authorize_admission_photo_read/upload`: trusted callers are the live signed-URL/upload Edge Functions. Teacher photo paths inherit the first-login gap in shared permission helpers; parent photo path remains separately session-bound.
- `rpc_website_site_origin_allowed` and `rpc_website_admission_submit`: intended caller is repository Edge Function `public-admission-submit`; that function slug is absent from live Edge inventory, so live trusted caller remains unverified.
- `rpc_telegram_connect_start/finish/disconnect`: service-role-only; source-level session/token weaknesses recorded in earlier Telegram lifecycle audit; no current live trusted caller found.

## 5. First-login / tenant implications

Service-role-only RPCs are not automatically first-login bypasses: an ordinary teacher cannot call them directly through anon/authenticated grants. Their risk is a trusted-server boundary risk. If a generic n8n/Edge dispatcher passes arbitrary user input to one of these functions with service_role, it can bypass the normal teacher-session authorization contract.

For session-token functions callable only by service_role, the server caller must enforce identity and action policy; the DB function's own checks still need parity and first-login controls. The current active Production Core's anon-key + session-token + canonical action registry contract is the intended safe pattern.

## 6. Verification status

- Live service_role-only RPC signatures and ACLs enumerated: YES.
- Definitions for app-session, legacy bootstrap, chat-send and get-my-data read: YES.
- Current live n8n graph checked for these legacy functions: YES; no use identified.
- Current GitHub frontend source search did not identify callers for the legacy app-session/get-my-data functions.
- Runtime authorization tests: NOT TESTED.
- Legacy function retirement/dependency proof: NOT COMPLETE.
- Any code, ACL, migration, workflow or production change: NONE.
