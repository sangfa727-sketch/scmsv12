# Teacher Login Authentication — Live RPC Security Review

**Date:** 2026-11-02  
**Scope:** Read-only review of live Supabase authentication RPC definitions, ACLs, and the deployed Google-login Edge Function. No SQL writes, migrations, credential tests, password guesses, or login attempts were performed.

## Executive result

The live teacher email/password and login-name/password RPCs have no rate-limit, attempt-counter, or lockout logic in their function bodies. Both functions are executable by `anon` and `authenticated`, verify the password with bcrypt-compatible `crypt()`, create a 32-byte random web-session token, and return `must_change_password` as a response field. They do **not** reject login when that flag is true.

The Teacher ID Card challenge/PIN flow also has no database-level failed-attempt counter or rate limiter. The deployed Google-login Edge Function (v3) performs Google ID-token validation but contains no rate-limit or attempt-throttling logic before calling the service-role-only Google login RPC.

These are confirmed gaps in the inspected database and Edge Function code. They do not prove that no external CDN, API gateway, WAF, or network-level rate limit exists; those layers were not independently inspected.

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

### 4. Google login — deployed Edge Function v3 + RPC

Live Supabase Edge inventory confirms `google-login` is ACTIVE at version 3 with `verify_jwt=false`. Its deployed source:
- Accepts public POST requests and performs custom Google ID-token verification via Google's tokeninfo endpoint.
- Checks audience, issuer, verified-email claim, and token expiry when an `exp` claim is present.
- Uses the service-role credential server-side to call `rpc_google_login`.
- Contains no IP/account-key rate limiter, database attempt counter, lockout, or retry delay before or after Google token verification.
- The called `rpc_google_login` is `SECURITY DEFINER` but its EXECUTE ACL is restricted to `postgres` and `service_role`; it is not a public direct RPC.

**Finding:** Google ID-token validation is present, and the privileged RPC is not directly executable by anon/authenticated. However, the inspected deployed Edge Function has no application-level rate limiting. External gateway/WAF controls remain unverified. The Edge Function is configured with wildcard CORS; this is not itself authentication, and browser-origin restrictions should not be treated as a rate-limit control.

### 5. Parent login rate-limit primitive — comparison only

Live `rpc_parent_login_rate_limit(p_key_hash, p_window_seconds, p_max_attempts)` exists and implements a database-backed fixed window with an atomic upsert/counter and an `allowed` result. Its ACL is restricted to `postgres` and `service_role`.

This is a parent-login control and is not called by the inspected teacher email, login-name, Teacher ID Card, or Google-login paths. The existence of this helper does not protect teacher login routes.


## Frontend-to-live-RPC route reconciliation (main branch source)

The current source entrypoints are not identical to the legacy RPC inventory:
- `js/00_landing.js` legacy modal calls `rpc_teacher_login` directly.
- The current landing sign-in link opens `showEmailSignInScreen()` in `js/19_google_auth.js`, whose `submitEmailLogin()` calls **`rpc_email_login`** directly using the public anon key.
- The live `rpc_email_login` definition is `SECURITY DEFINER`, executable by `anon` and `authenticated`, has no rate-limit/attempt/lockout logic, verifies with `extensions.crypt()`, creates a 32-byte session, and returns `must_change_password`.
- Unlike the generic failure branch in `rpc_teacher_login`, `rpc_email_login` returns a distinct `inactive` error for inactive accounts. This may reveal account status to unauthenticated callers and should be considered in generic-response policy.
- `js/00_landing.js` calls `rpc_teacher_card_login_start` then `rpc_teacher_web_login` directly with the public anon key.
- `js/19_google_auth.js` sends the Google ID token to the configured `google-login` Edge Function URL.
- In the inspected frontend files, no call to `rpc_teacher_login_by_login_name` was found. Its live existence and public EXECUTE ACL are confirmed, but whether another page/client consumes it remains unverified. Treat as an exposed public RPC until a full repository-wide caller inventory proves otherwise.

### Frontend first-login behavior

There are two distinct success handlers:
- Legacy `window.completeWebLogin()` in `js/00_landing.js` checks `result.must_change_password` and opens `openChangePasswordModal({ first_time: true })`.
- Current `_completeLogin()` in `js/19_google_auth.js` stores the flag in the web session but unconditionally calls `window.bootAfterLogin()`; it does not branch to the password-change modal.
- `window.bootAfterLogin()` in `js/14_app.js` calls `initApp()`.

Therefore the current email/Google flow does not itself enforce the first-login password-change screen. The Teacher ID Card path uses the legacy `completeWebLogin()` handler and does show the modal. This is a confirmed frontend control-flow gap in source, in addition to the previously confirmed server-side enforcement gap. Runtime UI verification was not performed.

### Current login route risk table

| Current route | Frontend target | DB/Edge control result | First-login UI |
|---|---|---|---|
| Current email/password | `rpc_email_login` | No DB rate limit; anon/authenticated EXECUTE | **Does not branch to change-password modal** |
| Legacy email modal | `rpc_teacher_login` | No DB rate limit; anon/authenticated EXECUTE | Shows modal |
| Teacher ID Card | start + `rpc_teacher_web_login` | No DB rate limit; failed PIN does not increment attempts | Shows modal |
| Google | `google-login` Edge → service-role RPC | No rate limit in deployed Edge/RPC | **Does not branch to change-password modal** |
| Login-name/password | `rpc_teacher_login_by_login_name` | No DB rate limit; anon/authenticated EXECUTE | No caller found in inspected frontend files |


## Cross-cutting first-login conclusion

Email/password, login-name/password, and Teacher ID Card login all create a web session and return the `must_change_password` flag rather than refusing session creation. Earlier audit evidence found that the shared permission helper and several business RPCs do not globally enforce this flag. Consequently, the flag is presently a frontend-visible state, not a proven database-wide access boundary.

The Google-login Edge Function calls a privileged RPC; this review confirms its caller path and lack of Edge-level throttling, but does not classify all Google account branches' first-login semantics. Those require a focused read of the full live `rpc_google_login` definition and caller-flow tests.

The separate `rpc_change_password` path is designed to clear the flag after a password change, but that does not compensate for missing enforcement on other business RPCs.


### Google first-login branch classification (full live RPC definition inspected)

The complete live `rpc_google_login` definition confirms:
- Already-linked Google account: creates a web session and returns the stored `must_change_password` value. It does not reject the session when the value is true.
- Invite redemption: creates an active teacher and web session with `must_change_password=false`.
- New-school registration: creates an active admin and web session with `must_change_password=false`.
- No matching account/invite/new-school request: returns `no_account` without a session.

This classifies the Google branches statically; it does not prove that invite/new-school creation is appropriate or safe under all business policies. Those branches need dedicated integration tests and invitation lifecycle review.

## Risk classification

| Control | Email/password | Login name/password | Teacher ID Card | Google |
|---|---|---|---|---|
| Credential/token verification | Present | Present | Present | Google ID-token validation present |
| Generic credential failure | Present | Present | Present | Token-specific errors |
| DB/Edge application rate limit | **Not present** | **Not present** | **Not present** | **Not present in deployed Edge/RPC** |
| Lockout / retry delay | **Not present** | **Not present** | **Not present** | **Not present in deployed Edge/RPC** |
| Creates session with first-login flag true | **Yes** | **Yes** | **Yes** | **Yes, linked account only** |
| Public direct RPC EXECUTE | Yes | Yes | Yes | No; service-role-only RPC via Edge |

## Required remediation sequence (not implemented)

1. Verify CDN/API gateway/WAF throttling independently for all four teacher login routes. Do not treat frontend throttling or CORS as a security control.
2. Add a server-side, atomic, abuse-resistant rate-limit boundary for email, login-name, Google-login, and Teacher ID Card routes. Use keyed hashes rather than storing raw identifiers; apply both source/IP and account-key dimensions where feasible. Ensure limiter failure is fail-closed.
3. Add equivalent failed-attempt throttling to Teacher ID Card challenge verification; decide whether failed attempts consume/invalidate the challenge or increment a bounded counter. Preserve atomic challenge consumption on success.
4. Establish one database-enforced first-login gate across bootstrap, sensitive reads, business writes, admin actions, and AI authorization. Permit only password change and safe logout/session termination until the flag is cleared.
5. Read and classify all branches of the full live `rpc_google_login` definition; add tests for existing-account, invite, and new-school paths.
6. Add disposable-PostgreSQL runtime tests for threshold boundaries, concurrency, reset windows, generic errors, direct RPC bypass, first-login restrictions, and cross-school isolation.
7. Reconcile deployed Edge source against repository source before changing any implementation.

## Evidence limits

- Evidence is live PostgreSQL function definitions/ACL metadata and deployed Supabase Edge Function inventory/source captured during this review.
- No login attempts, password guesses, user data reads, or production mutations were performed.
- No runtime brute-force, concurrency, replay, or WAF/gateway tests were run.
- Absence of rate limiting in inspected RPC/Edge source is confirmed; absence of protection at every upstream network layer is **not** established.
- No remediation, deployment, PR creation, merge, or production migration was performed.
