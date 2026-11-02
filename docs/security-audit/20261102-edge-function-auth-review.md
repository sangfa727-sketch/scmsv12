# SCMS v12 Production Security Audit — Live Edge Function Auth Review (2026-11-02)

## Scope

- Live Supabase project: `rszgbryucqwmrdbsgwbb`.
- Read-only inspection of active Edge Function inventory and deployed function source.
- Functions inspected: `google-login` v3, `parent-google-login` v3, `upload-school-asset` v6, `student-photo-signed-urls` v2, `admission-photo-signed-urls` v2.
- All five report `verify_jwt=false`. This disables automatic Supabase JWT verification; it is not automatically a vulnerability because the handlers implement custom authentication (Google ID token or SCMS session token). Each custom boundary must be reviewed.
- No function was invoked; no secrets, real tokens, student rows or parent rows were used. No function was deployed or modified.

## 1. `upload-school-asset` v6

Positive controls:
- Requires POST and bounded multipart request (5 MiB + 128 KiB); file limit 3 MiB for student/admission photos and 5 MiB for other assets.
- Accepts only JPEG/PNG/WebP and verifies file signatures against declared MIME type.
- Looks up `app_web_sessions` using supplied session token, checks expiry, then verifies active teacher and exact teacher/session school + role parity.
- Requires active school.
- Logo/cover uploads require admin/super_admin role.
- Student and admission uploads call server-side `rpc_authorize_student_photo_upload` / `rpc_authorize_admission_photo_upload`, and verify returned school/target IDs before constructing the Storage object path.
- Uses service_role only server-side; creates UUID object names and disables upsert.

Gaps/candidates:
- Does not check `teachers.must_change_password=false`. Thus the upload route is a teacher-web business operation reachable during forced-reset state unless another gate exists upstream. No such upstream gate was demonstrated in the inspected function.
- The `teacher` upload kind requires only a valid active teacher session and writes under the session school's `teacher/` prefix; there is no separate teacher-specific permission RPC. This may be intended self-photo behavior, but it needs an explicit product contract.
- No rate limiter was found in this function. Body/file bounds mitigate resource use, but repeated uploads remain a rate/flood test item.
- CORS allows `*`; because auth is a request-body bearer session token rather than an ambient cookie, CORS alone does not prove CSRF, but token handling and origin policy should be reviewed.

## 2. Student/admission signed-URL functions

### `student-photo-signed-urls` v2
- `Cache-Control: private, no-store`; JSON body limited to 32 KiB; 1–100 unique student IDs.
- Each student ID is independently passed to service-role-only `rpc_authorize_student_photo_read`.
- Authorization RPC supports either:
  - a valid parent session for exactly the requested student and active school/student, or
  - a teacher web session with exact teacher/session school + role parity, active teacher/school, and `web_has_student_permission('students.view')`.
- Object path must remain under the returned school prefix and rejects traversal/backslash patterns. Signed URLs expire after 300 seconds.
- Parent path is intentionally separate from teacher first-login policy. Teacher path inherits the shared helper's missing first-login check. This is a source-level gate gap for teacher access, not a demonstrated cross-school leak.

### `admission-photo-signed-urls` v2
- `Cache-Control: private, no-store`; body limited to 32 KiB; 1–100 validated unique numeric admission IDs.
- Each ID is authorized through service-role-only `rpc_authorize_admission_photo_read`.
- Authorization checks `admissions.view` through `private.web_has_permission`, then verifies active teacher, matching school/role, active school and same-school admission row.
- Validates the authorized object path against the exact admission/school prefix, including legacy path form; signs for 300 seconds.
- It inherits the shared permission helper's missing first-login gate. No runtime IDOR/path exploit was tested.

## 3. Google login functions

### `parent-google-login` v3 — stronger fail-closed pattern
- Request body bounded to 16 KiB and JSON content type required.
- Google ID token checks audience, issuer, verified email, mandatory numeric expiry and non-empty email.
- IP limit: 30 attempts / 15 minutes using trusted `cf-connecting-ip` only when valid.
- Verified-email limit: 10 attempts / 15 minutes.
- Rate-limit keys are HMAC-SHA256 using server-side service-role key; raw IP/email are not stored in the rate-limit table.
- Rate-limit service failure returns 503 (fail-closed); rate-limited responses return 429 and Retry-After.
- Calls service_role-only `rpc_parent_google_login` after Google verification and limits.
- Parent login remains a separate parent-session path.

### `google-login` v3 — hardening candidates
- Verifies Google ID token with Google tokeninfo, audience, issuer and verified-email checks, then calls service_role-only `rpc_google_login`.
- Unlike the parent function, this handler does not bound request-body size and has no visible IP/email rate limiter.
- Expiry check is conditional: `if (claims.exp && Number(claims.exp) < nowSec)`; missing or malformed expiry does not fail closed at this code layer. Google tokeninfo is an upstream validator, so this is a hardening candidate, not proof of an accepted expired token.
- `rpc_google_login` itself is service_role-only and trusts the Edge Function to supply verified Google subject/email. Therefore this Edge Function is a critical authentication trust boundary.
- CORS wildcard is present. No browser/session token exploit was demonstrated.

## 4. Authorization RPC dependencies

Exact live definitions inspected:
- `rpc_authorize_student_photo_upload`: active teacher + exact session school/role parity + active school; same-school student; `web_has_student_permission('students.edit')`.
- `rpc_authorize_admission_photo_upload`: `web_has_permission('admissions.manage')`, then active teacher/session parity/active school and same-school admission.
- `rpc_authorize_student_photo_read`: parent branch binds exact parent session to requested student/school; teacher branch requires exact session/teacher school+role parity and `web_has_student_permission('students.view')`; path checks reject traversal and shared object reuse.
- `rpc_authorize_admission_photo_read`: `web_has_permission('admissions.view')`, then active teacher/session parity/active school and same-school admission; validates current/legacy object path patterns.
- These authorization RPCs are service_role-only and are intended for the Edge Function server-side caller. Student/Admission teacher paths inherit the known first-login gap in the shared permission helper. Parent photo reads remain separately authenticated.

## 5. Updated priorities

1. Include all Edge Functions and server-side authorization RPCs in the teacher-web first-login endpoint ledger; the DB RPC catalog alone is not a complete API inventory.
2. First-login gate coverage must include upload-school-asset, student-photo-signed-urls (teacher branch), admission-photo-signed-urls and their authorization RPCs. Preserve parent photo-read flow.
3. Harden `google-login` with bounded body parsing, rate limiting, and mandatory numeric expiry validation consistent with `parent-google-login`; verify the external tokeninfo contract and add tests before changing it.
4. Trace the UI flow for `kind=teacher` upload and confirm it can update only the caller's own photo/asset reference.
5. Keep service_role secrets server-only. The inspected Edge Functions keep them in Deno environment variables and do not return them.

## Verification status

- Live Edge Function inventory and source read: YES.
- Relevant live authorization RPC definitions read: YES.
- Runtime tests, request fuzzing, token replay, rate-limit tests: NOT TESTED.
- Deploy/configuration changes: NONE.
- CI Green: NOT VERIFIED.
