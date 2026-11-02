# SCMS v12 — Teacher ID Card Login Security Review (2026-11-02)

## Scope

Read-only inspection of live RPC definitions/ACLs, challenge/card table schema/indexes, and source migrations. No login attempt, password guess, card token, challenge, session token or real account was used.

## Flow reviewed

1. Admin creates a teacher card using `rpc_admin_create_teacher_card`.
   - Requires unexpired active same-school admin/super_admin session with exact school/role parity.
   - Target teacher must be same-school, active, have email; non-super_admin cannot issue card for super_admin.
   - Generates 24 random bytes (hex), stores SHA-256 token hash, revokes prior active cards, returns raw token once.
2. Public/anon `rpc_teacher_card_login_start(p_token)`.
   - Requires token length >=20, hashes token, checks active non-revoked/unexpired card and active same-school teacher with email.
   - Updates `last_used_at`, creates random 32-byte challenge, stores only challenge hash, sets expiry to now + 2 minutes.
   - Returns raw challenge and teacher identity fields, with `requires_pin=true`.
3. Public/anon `rpc_teacher_web_login(p_challenge,p_password,p_device_ua)`.
   - Requires challenge length >=32 and non-empty password.
   - Locks challenge row FOR UPDATE; checks unconsumed and expiry.
   - Looks up teacher in exact challenge teacher/school; requires active teacher, email and password hash; verifies password via `crypt`.
   - On password failure, returns generic invalid_credentials. The challenge is not consumed on failed password attempts.
   - On success, atomically marks challenge consumed, creates a new 32-byte web session token and returns `must_change_password`.

## Confirmed static gaps / candidates

1. **No attempt throttling found in the two login RPCs.**
   - Neither definition contains an attempt counter, lockout, rate-limit helper or per-card/per-IP limiter.
   - `teacher_card_login_challenges` columns: challenge_id, challenge_hash, card_id, teacher_id, school_id, expires_at, consumed_at, created_at. No attempt count, failed-attempt counter or client identity field.
   - Indexes: unique challenge_hash, PK challenge_id, expiry index for unconsumed challenges. No rate-limit key/index.
   - The inspected card foundation migration also contains no rate-limit, attempt-count, failed-attempt or lockout logic.
   - Therefore a caller holding a valid 2-minute challenge can make repeated password attempts until expiry, subject to any external gateway limit not inspected. This is a **CONFIRMED-STATIC absence of DB-level throttling**, not a demonstrated successful brute-force.
2. **Failed attempts do not consume the challenge.**
   - This preserves retry UX but increases guessing surface within the two-minute window.
   - Runtime attempt behavior was not tested.
3. **First-login flag is returned but not enforced here.**
   - On successful login, the function creates a web session even if `must_change_password=true`, then returns the flag to the client.
   - The shared teacher-web permission helpers currently do not enforce the flag. The broader first-login gate gap therefore includes the teacher-card login path.
4. **Card challenge token is a bearer proof.**
   - It is 32 random bytes and stored hashed; one-time consumption is enforced only after successful password verification.
   - Challenge response includes teacher name, role and school ID; this is metadata disclosure to a caller holding a valid card token. No personal data beyond these fields was assessed.
5. **Card issuance concurrency remains a candidate.**
   - The create function revokes prior active cards then inserts a new one.
   - Live indexes include unique token_hash and card_id, but no partial unique index enforcing one unrevoked card per teacher. Concurrent issuance could leave more than one active card if both transactions interleave; no runtime reproduction.

## Positive controls

- Raw teacher-card token is not stored; only SHA-256 hash.
- Token has 192 bits of random entropy.
- Card must not be revoked or expired.
- Teacher must be active and same-school as card.
- Challenge is 256-bit random, stored as hash and expires in two minutes.
- Challenge row is locked FOR UPDATE and consumed atomically after successful password verification.
- Password failure response does not reveal whether teacher/card details were correct.
- Successful login returns the first-login flag.

## Required next tests / remediation design (not implemented)

- Add distributed rate limits keyed by card/challenge and a privacy-preserving client/IP identity, with fail-closed behavior if limiter unavailable.
- Add bounded failed-attempt counter and invalidate challenge/card after threshold; define safe recovery and admin reset.
- Consider consuming/incrementing attempt atomically under the same row lock on every failed password attempt.
- Add login abuse tests: repeated wrong password, concurrent guesses, expired challenge, replay after success, revoked card, inactive teacher, role/school changes.
- Add first-login tests proving every teacher-web business RPC is denied until password reset, including card-login sessions.
- Add concurrent card-issuance test and a database invariant if one active card per teacher is required.
- Verify any API gateway/WAF throttling separately; do not assume it exists based on source alone.

## Verification status

- Live card/login RPC definitions and grants inspected: YES.
- Challenge/card columns and indexes inspected: YES.
- Relevant migrations inspected: YES.
- Runtime login/guess/replay/concurrency tests: NOT TESTED.
- External gateway/WAF rate-limit configuration: NOT INSPECTED.
- Code/DB/Edge/workflow changes: NONE.
