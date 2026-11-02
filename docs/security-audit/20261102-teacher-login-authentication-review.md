# Teacher Login Authentication — Live RPC Security Review

**Date:** 2026-11-02  
**Scope:** Read-only review of live Supabase authentication RPC definitions and ACLs for teacher email/password, login-name/password, Teacher ID Card, plus comparison with the parent rate-limit primitive. No SQL writes, migrations, credential tests, password guesses, or login attempts were performed.

## Executive result

The live teacher email/password and login-name/password RPCs have no rate-limit, attempt-counter, or lockout logic in their function bodies. Both functions are executable by `anon` and `authenticated`, verify the password with bcrypt-compatible `crypt()`, create a 32-byte random web-session token, and return `must_change_password` as a response field. They do **not** reject login when that flag is true.

This is a confirmed database-function-level control gap. It does not prove that no API gateway, WAF, edge proxy, or frontend throttle exists; those layers were not verified in this review.

## Live RPC findings

### 1. Email/password — `rpc_teacher_login(p_email, p_password, p_device_ua)`

Observed:
- `SECURITY DEFINER`; EXECUTE ACL includes `anon`, `authenticated`, and `service_role`.
- Normalizes email to lowercase/trimmed form and looks up the teacher by email.
- Requires active teacher, non-empty email, non-null password hash, and successful `extensions.crypt()` comparison.
- Returns generic `invalid_credentials` for missing/inactive/mismatched account or password.
- On success creates a random 32-byte session token and inserts into `app_web_sessions`.
- Returns `must_change_password` from the teacher record.
- Function body contains no rate-limit call, failed-attempt counter, lockout, or delay.

**Finding:** A caller with direct RPC access can repeatedly submit password guesses unless an external layer limits the requests. The function itself does not enforce first-login restriction; it creates a session even when `must_change_password=true`.

### 2. Login-name/password — `rpc_teacher_login_by_login_name(p_login_name, p_password, p_device_ua)`

Observed:
- `SECURITY DEFINER`; EXECUTE ACL includes `anon`, `authenticated`, and `service_role`.
- Normalizes login name to lowercase/trimmed form and looks up the teacher by login name.
- Applies active-account, non-empty login name, password-hash, and `crypt()` checks.
- Returns generic `invalid_credentials` on failure.
- On success creates a random 32-byte session token and inserts into `app_web_sessions`.
- Returns `must_change_password`.
- Function body contains no rate-limit call, failed-attempt counter, lockout, or delay.

**Finding:** Same brute-force and first-login session-creation gaps as email/password.

### 3. Teacher ID Card — `rpc_teacher_card_login_start` + `rpc_teacher_web_login`

Observed:
- Both are `SECURITY DEFINER`; both are executable by `anon` and `authenticated`.
- Card start hashes the supplied card token, checks active/unexpired card and active teacher, then creates a random 32-byte challenge whose hash is stored with a two-minute expiry.
- The PIN/password step locks the challenge row, rejects missing/expired/consumed challenges, and verifies the teacher password.
- Successful password verification consumes the challenge and creates a web session.
- Failed password verification returns `invalid_credentials` **without consuming the challenge or incrementing a database attempt counter**.
- Neither function body contains a rate-limit or lockout control.
- The successful response also returns `must_change_password`; the PIN login does not reject a teacher whose flag is true.

**Finding:** Challenge expiry and one-time consumption after success are useful controls, but do not replace failed-attempt throttling. Repeated guesses may be possible during the two-minute challenge window unless an external layer limits them. This static review did not attempt to reproduce the behavior.

### 4. Parent login rate-limit primitive — comparison only

Live `rpc_parent_login_rate_limit(p_key_hash, p_window_seconds, p_max_attempts)` exists and implements a database-backed rolling fixed window with an atomic upsert/counter and an `allowed` result. Its ACL is restricted to `postgres` and `service_role`.

This is a parent-login control and is not called by the teacher email, login-name, or Teacher ID Card RPCs. The existence of this helper does not protect teacher login routes.

### 5. Google login — boundary note

Live `rpc_google_login` is `SECURITY DEFINER` but its EXECUTE ACL is limited to `postgres` and `service_role`; it is not a public direct teacher-login RPC. The database function body contains no rate-limit/attempt logic. Any Google-login throttling must therefore be verified at its trusted Edge Function/gateway caller; this review does not claim that the complete Google route is unthrottled.

## Cross-cutting first-login conclusion

Email/password, login-name/password, and Teacher ID Card login all create a web session and return the `must_change_password` flag rather than refusing session creation. Earlier audit evidence found that the shared permission helper and several business RPCs do not globally enforce this flag. Consequently, the flag is presently a frontend-visible state, not a proven database-wide access boundary.

The separate `rpc_change_password` path is designed to clear the flag after a password change, but that does not compensate for missing enforcement on other business RPCs.

## Risk classification

| Control | Email/password | Login name/password | Teacher ID Card |
|---|---|---|---|
| Password verification | Present | Present | Present |
| Generic credential failure | Present | Present | Present |
| DB rate limit / attempt counter | **Not present** | **Not present** | **Not present** |
| Lockout / retry delay | **Not present** | **Not present** | **Not present** |
| Creates session with first-login flag true | **Yes** | **Yes** | **Yes** |
| Public direct RPC EXECUTE | Yes | Yes | Yes |

## Required remediation sequence (not implemented)

1. Confirm the actual frontend → Supabase RPC and any Edge/gateway/WAF path for each teacher login route.
2. Add a server-side, atomic, abuse-resistant rate-limit boundary for email and login-name routes. Use keyed hashes rather than storing raw identifiers; apply both source/IP and account-key dimensions where feasible. Ensure limiter failure is fail-closed.
3. Add equivalent failed-attempt throttling to Teacher ID Card challenge verification; decide whether failed attempts consume/invalidate the challenge or increment a bounded counter. Preserve atomic challenge consumption on success.
4. Establish one database-enforced first-login gate across bootstrap, sensitive reads, business writes, admin actions, and AI authorization. Permit only password change and safe logout/session termination until the flag is cleared.
5. Add disposable-PostgreSQL runtime tests for threshold boundaries, concurrency, reset windows, generic errors, direct RPC bypass, first-login restrictions, and cross-school isolation.
6. Verify external gateway/WAF limits independently; do not treat frontend throttling as a security control.

## Evidence limits

- Evidence is live PostgreSQL function definitions and ACL metadata read during this review.
- No login attempts, password guesses, user data reads, or production mutations were performed.
- No runtime brute-force, concurrency, replay, or WAF/gateway tests were run.
- Function-body absence of rate limiting is confirmed; absence of protection at every upstream network layer is **not** established.
- No remediation, deployment, PR creation, merge, or production migration was performed.
