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


## Expanded live first-login gate audit — 2026-11-02

**Scope:** Read-only live PostgreSQL function-definition and ACL inspection. This expands the cross-cutting conclusion above; it does not change any RPC, table, policy, Edge Function, or frontend source.

### Server-side gate findings

1. `rpc_web_bootstrap(p_session_token)` validates session expiry, active teacher status, and school/role parity, then returns school configuration, class lists, assignments, and effective permissions. It does **not** select or test `teachers.must_change_password`. It also refreshes the session expiry to 30 days.
2. `rpc_web_session_verify(p_session_token)` selects and returns `must_change_password`, but does not reject a valid session when the flag is true. It refreshes the session expiry to 30 days before returning success.
3. `private.web_has_permission(...)` validates a live session, active teacher, role permission, explicit teacher override, and class/subject assignment. It does **not** check `must_change_password`.
4. The related helpers `private.web_has_student_permission`, `private.web_has_student_class_permission`, `private.web_has_health_student_permission`, and `private.web_has_student_record_permission` also do not enforce the first-login flag. The health helper constrains permission keys to `health.view` / `health.edit` and checks student school/class scope, but it still accepts a session whose teacher must change password.
5. Exception in the AI path: `private.rpc_ai_registry_lookup` explicitly requires an active school and teacher with `COALESCE(must_change_password,false)=false`. The live AI execution authorization function also references the flag. This is a path-specific control, not a global gate shared by ordinary application RPCs.

### Breadth of the live RPC inventory

A definition-text inventory of public functions returned **189 session-bound candidates** (matched by `app_web_sessions` and/or `p_session_token` references):
- **176** do not reference `must_change_password` in their own function body.
- **13** do reference the flag; this set includes login/session functions, teacher account administration functions, and AI execution authorization. A text reference alone does not establish that every branch is a blocking gate.
- **82** candidates call `private.web_has_permission`; that helper itself has no first-login check.
- **18** candidates call `private.web_has_student_permission`; its helper chain also has no first-login check.

These counts are a static inventory signal, not a proof that all 189 functions are independently callable or all are business operations. The search intentionally captures helper-mediated session paths and requires per-function semantic classification. ACLs and representative definitions were inspected separately. A candidate not mentioning the flag may still have other authentication, role, tenant, or permission controls; those controls do not substitute for a first-login gate.

### Representative bypass paths established by source inspection

- **Bootstrap / sensitive read:** `rpc_web_bootstrap` returns school metadata, class/assignment data, and permissions before a required password change.
- **Permission-mediated writes:** RPCs using `private.web_has_permission` inherit a helper that checks role/override/assignment but not first-login state.
- **Student and health operations:** `private.web_has_student_permission` and `private.web_has_health_student_permission` enforce school/class/permission constraints but not first-login state; health visit and health-profile write RPCs use these helpers.
- **Chat:** `rpc_chat_direct_send` validates active session and conversation membership without checking the flag. `rpc_chat_announcement_create` calls the permission helper, which also lacks the flag check.
- **Admin operations:** Representative invite/list/create/deactivate teacher RPCs validate active admin session and role, but do not enforce the caller's first-login flag. Some teacher-creation/reset functions reference the flag for the *target* account's setup state; this is not evidence of a gate on the acting admin session.
- **AI:** The AI registry lookup and execution authorization path contain first-login checks. Do not infer that this protects manual RPC callers.

### Current conclusion

**First-login password change is not a database-wide authorization boundary.** The flag is surfaced by session verification and login responses, and the current email/Google frontend does not enforce the change-password screen. Meanwhile, the bootstrap RPC and many session-bound business RPCs continue to accept the session. A teacher whose flag is true may therefore have access to application bootstrap data and may be able to call non-AI business RPCs directly, subject to each RPC's other permission checks.

The correct remediation architecture is one shared, server-enforced session predicate that validates session expiry, active teacher, school/role parity, active school as required, and `must_change_password=false`; it must be applied consistently to all business reads, writes, admin actions, chat, storage authorization, and AI execution. The allowlist during first-login lock should be deliberately narrow: password change, logout, and only the minimum session/bootstrap response needed to render the password-change flow. Avoid using a frontend modal as the security boundary.

### Disposable database runtime-test plan (not executed)

Run only against a disposable PostgreSQL/Supabase test database with synthetic schools, teachers, sessions, and records. No production session token or real student data should be used.

| Test | Setup / action | Required result |
|---|---|---|
| FL-01 | Active teacher; `must_change_password=true`; call session verify | Return state sufficient to route to password change; do not grant general app bootstrap |
| FL-02 | Same session; call `rpc_web_bootstrap` | Deny or return only minimal password-change bootstrap; no classes, permissions, school config, or personal data |
| FL-03 | Same session; call permission-mediated read and write RPCs | Fail closed with stable `password_change_required` result; no row read/write |
| FL-04 | Same session; call student/health helpers and health RPCs | Fail closed before student/health data access or mutation |
| FL-05 | Same session; call chat direct/group/department/announcement RPCs | Fail closed; no message read, send, membership, or announcement mutation |
| FL-06 | Same session; call admin invite/list/create/deactivate/reset RPCs | Fail closed; no administrative data exposure or mutation |
| FL-07 | Same session; call AI registry, authorize, reserve, complete, confirmation RPCs | Consistent first-login denial at every stage; no execution reservation/authorization side effects |
| FL-08 | Same session; call password change with valid new password | Success; flag cleared atomically; session remains correctly scoped |
| FL-09 | After FL-08, retry FL-02 through FL-07 | Normal role/permission/tenant rules apply; first-login gate no longer blocks |
| FL-10 | Same teacher with expired/revoked session or inactive status | All protected operations fail closed |
| FL-11 | School A first-login session supplies School B record identifiers | Denied; no cross-school read/write or existence leakage |
| FL-12 | Two concurrent requests race password change vs business write | Business write cannot pass before committed flag clear; no TOCTOU bypass |
| FL-13 | Change role, deactivate teacher, or deactivate school after session creation | Sensitive operations revalidate current state and deny stale session |
| FL-14 | Direct PostgREST RPC calls bypass frontend | Same denial as UI path; no reliance on hidden buttons or modal state |

**Assertions:** Verify response code/body, database row snapshots before/after, audit events, and absence of side effects. Include both anon-key direct RPC invocation and the normal frontend path. Use transaction rollback where safe, but do not rely on rollback to neutralize external side effects. Add concurrency tests with independent connections.

### Evidence limits and next work

- The 189/176/82/18 values are based on live function-definition text matching and should be treated as an inventory baseline, not a complete semantic review.
- This pass did not execute any RPC with a real or synthetic session; no runtime bypass has been reproduced.
- No production mutation, migration, deployment, PR, merge, or n8n workflow change was performed.
- Next audit work: enumerate all 189 candidates by functional domain and risk (sensitive reads, ordinary reads, writes, admin, chat, storage, AI), inspect every nontrivial helper chain and ACL, then prepare the shared-gate design and disposable test harness. Implementation remains approval-gated.


### Domain-level candidate distribution

The following grouping uses RPC-name heuristics for triage. It is not a semantic authorization classification; every candidate still needs individual body, helper-chain, ACL, and side-effect review.

| Domain bucket | Session-bound candidates | No direct first-login flag reference |
|---|---:|---:|
| Chat | 33 | 33 |
| Students / parent | 25 | 25 |
| Other / shared utilities | 31 | 30 |
| Academics | 17 | 17 |
| Billing | 14 | 14 |
| Admin / teacher administration | 12 | 9 |
| Health / safety | 10 | 10 |
| Admissions | 9 | 9 |
| AI | 8 | 6 |
| Auth / teacher session | 8 | 1 |
| Library | 7 | 7 |
| Storage / media | 7 | 7 |
| Transport | 5 | 5 |
| Attendance | 3 | 3 |
| **Total** | **189** | **176** |

The strongest immediate risk concentration is ordinary Chat and student/parent functionality, followed by health/safety, billing, academics, admissions, and storage/media. These are candidate counts, not confirmed vulnerabilities per individual RPC; existing tenant, role, membership, permission, and data-scope controls must be evaluated independently. Nevertheless, because the common permission helpers do not enforce the first-login flag, helper-mediated authorization does not currently establish the missing global restriction.


## Inventory methodology correction and domain review — 2026-11-02

**This section supersedes the earlier 189 / 176 / 82 / 18 inventory counts and the earlier domain table.** The initial scan used either `app_web_sessions` or the generic `p_session_token` text marker. That over-included parent-session RPCs and functions with token-shaped parameters that were not proven to be teacher web-session paths. The earlier counts must not be used as a final teacher RPC inventory.

### Corrected live inventory

The corrected scan uses:
- direct references to `public.app_web_sessions`; or
- explicit calls to the teacher authorization helpers `private.web_has_permission`, `private.web_has_student_permission`, or `private.web_has_health_student_permission`.

Results:
- **175** public function definitions directly reference `app_web_sessions`.
- **162 / 175** do not reference `must_change_password` in their own definition.
- **106** public function definitions call one or more of the three teacher permission helpers above.
- **182** functions in the deduplicated union (direct session reference or teacher helper caller).
- **169 / 182** in that union do not reference `must_change_password` in their own definition.
- The earlier generic-token scan separately found **5** parent-session candidates and **11** token-argument-only candidates; these must not automatically be counted as teacher-session RPCs.

These are static definition-text candidate counts. They do not mean that every candidate is a user-facing business RPC, that every no-flag function is independently exploitable, or that the 13 direct definitions containing the flag all enforce it as a blocking gate. The 182-function set is the current audit inventory baseline; per-function semantic classification remains in progress.

### Corrected domain distribution

The grouping below is heuristic by RPC name and is intended for triage only. It covers the 182-function union, including direct teacher session references and helper-mediated callers.

| Domain | Candidates | No direct first-login flag reference |
|---|---:|---:|
| Chat | 33 | 33 |
| Students / parent-facing school operations | 26 | 26 |
| Other / shared utilities | 31 | 30 |
| Academics | 17 | 17 |
| Billing | 11 | 11 |
| Admin / teacher administration | 12 | 9 |
| Health / safety | 10 | 10 |
| Admissions | 11 | 11 |
| AI | 7 | 5 |
| Auth / teacher session | 8 | 1 |
| Library | 7 | 7 |
| Transport | 5 | 5 |
| Attendance | 3 | 3 |
| Storage / media | 1 | 1 |
| **Total** | **182** | **169** |

### High-priority semantic review: Chat

The live Chat inventory contains **33** teacher-session candidates. The inspected examples are all `SECURITY DEFINER` functions with EXECUTE granted to `anon` and `authenticated`; therefore the session token validation inside each function remains the effective application authentication boundary. None of the inspected Chat definitions references `must_change_password`.

Positive controls observed:
- Direct messages check conversation membership and constrain message reads/writes by the session school.
- Group messages check group membership and school scope; send also checks group OPEN status.
- Department messages check active department and membership for non-admin staff; admin roles have a school-scoped management path.
- Inquiry reads/sends check school and creator/member relationships; inquiry status assignment is admin-role restricted and assignee is validated within the same school.
- Official announcement listing joins the recipient row for the current teacher and school; mark-read updates only the current teacher's recipient row.
- Announcement creation checks communication permission or admin role and constructs recipients from the same school.

First-login gap:
- These membership, school, role, and permission checks do not establish that the actor has completed the mandatory first password change.
- Consequently, an otherwise valid first-login teacher session may still pass Chat membership checks and read/send messages or use announcements, subject to the specific Chat operation's other authorization rules.
- This is a first-login policy gap, not evidence of cross-school Chat leakage. Cross-school isolation still requires its own runtime tests.

### High-priority semantic review: Health / safety

The live Health set contains **10** candidates, all without a direct `must_change_password` reference. Inspected operations include:
- `rpc_get_health_profile`: reads health profile, immunizations, and visit history after `health.view` student permission.
- `rpc_add_health_visit`, `rpc_add_vaccination`, `rpc_upsert_health_profile`: write sensitive student health records after `health.edit` student permission.
- `rpc_save_incident` / `rpc_update_incident`: use incident permission checks and school-scoped student/incident resolution.
- Delete operations use health or incident permission checks.

The health helper correctly constrains the allowed permission key to health view/edit and validates student school/class authorization, but it does not check the teacher's first-login flag. Treat these records as highly sensitive; runtime tests must assert no health data is returned and no write/delete side effect occurs while first-login is required.

### High-priority semantic review: Student data

The corrected inventory contains **26** student / parent-facing school-operation candidates. Representative observations:
- `rpc_get_students` checks `students.view` and limits records to the session school and permitted classes, but returns parent contact fields including phone numbers, email, and Telegram ID along with student data.
- `rpc_register_student` checks class-level `students.edit` permission and writes within the session school.
- `rpc_update_student`, `rpc_delete_student`, activation/deactivation, transport, QR, and photo authorization paths use student-level permission helpers or school scoping.
- The student permission helpers do not enforce the first-login flag.

Thus the remaining first-login gap includes sensitive student/parent reads and student record mutations, even where the underlying role/class/school checks are present and effective for ordinary sessions.

### Public EXECUTE posture

For the inspected Chat and Health examples, function ACLs show `anon` and `authenticated` EXECUTE and the functions are `SECURITY DEFINER`. This is not automatically a defect: the RPCs are designed to validate an application session token in the function body. It does mean that a direct PostgREST call can reach the same function and must receive the same first-login denial; frontend-only gating is insufficient.

### Revised next-work order

1. Complete Chat's remaining 33-function semantic matrix, including direct/group/grade/department/inquiry/announcement membership, admin branches, and read-marker side effects.
2. Complete Health's 10-function matrix and Student/Parent's 26-function matrix, emphasizing sensitive reads and destructive writes.
3. Complete Billing's 11 and Admin's 12 candidate definitions, distinguishing helper wrappers from actual business RPCs and actor-vs-target first-login flag references.
4. Review the remaining 90 candidate functions by domain, including admission, academic, attendance, library, transport, storage, and AI.
5. Reconcile every inventory row against frontend callers, ACL, helper chain, school scope, side effects, and the canonical AI action registry.
6. Build disposable-database runtime tests only after semantic classification; no live production RPC invocation with real sessions.

No production data was queried beyond function catalog definitions and metadata. No student or parent records, photos, or real session tokens were accessed. No RPC was executed. No production changes, PR, merge, or n8n workflow action occurred.


### Chat inventory matrix — deeper definition review

A per-function metadata pass over the Chat RPC namespace confirms **33 teacher-session Chat candidates**. All 33 are `SECURITY DEFINER`, grant EXECUTE to `anon`, and contain no direct `must_change_password` reference. This means their in-function session validation is reachable through direct anon-key/PostgREST invocation, not only through the UI.

The 33 split into the following families:
- Direct conversations/messages: 5
- Grade chat: 5
- Group chat: 5
- Department chat: 6
- Inquiry tickets: 6
- Official announcements: 4
- Staff directory / admin grade-target helpers: 2

Source-level control review:
- Direct conversation open resolves the peer by the actor's school and active teacher status; messages require a matching direct-member row scoped to the actor's school.
- Grade open/send resolves the grade from active students in the actor's school and requires an admin role or active teacher class assignment.
- Group open/send/list require group membership and actor school scope. Group creation adds the actor as OWNER and only adds active teachers found in the same school.
- Department open/send require an active department and, for non-admins, active department membership in the actor's school. Department member assignment and department upsert are admin/super_admin-only and validate active target teachers in the same school.
- Inquiry open/send enforce same-school ticket scope plus creator/member checks; update is admin/super_admin-only and validates the assignee as an active same-school teacher.
- Announcement list/mark-read scope recipient rows to the current teacher and school. Creation requires communication permission or admin/super_admin and builds recipients from the actor's school.
- Staff directory and grade-target helpers restrict their result sets to the actor's school; grade-target helper is admin/super_admin-only.

**First-login disposition:** All 33 remain blocked from production approval until a common first-login gate is applied. Existing membership/role/school checks are useful independent controls but do not replace the password-change requirement.

**Separate legacy function:** `rpc_chat_send(p_school_id,p_channel,p_teacher_id,p_teacher_name,p_text)` is a distinct non-session-parameter function and is not one of the 33 teacher-session candidates. The inspected ACL does not grant `anon` EXECUTE. Its caller-supplied actor identity and school parameters still require a separate caller/ACL review; do not treat it as protected by the first-login gate or the session-bound Chat RPC design.


### Shared teacher permission helper chain — definition-level review

The five live private helper definitions were inspected directly. All are `SECURITY DEFINER`; none references `must_change_password`.

- `private.web_has_permission`: validates nonblank session/permission, unexpired `app_web_sessions`, active teacher, and exact teacher/session school and role parity. It resolves active permission scope, role permission, most recent teacher override, and class/subject assignment. It correctly fails closed on missing scope/permission/assignment. **Missing:** first-login flag check.
- `private.web_has_student_class_permission`: validates the session and active teacher, delegates to `web_has_permission`, then checks admin/coordinator role or active class assignment. **Missing:** first-login flag check, inherited from its helper.
- `private.web_has_student_permission`: resolves the student's class through a matching school/session row, then delegates to the class helper. **Missing:** first-login flag check, inherited from its helper.
- `private.web_has_health_student_permission`: restricts keys to `health.view` / `health.edit`, validates active teacher and session school/role parity, confirms the student is in the same school, requires class-scoped active permission definition, checks role permission/teacher override, and enforces role/class assignment. **Missing:** first-login flag check.
- `private.web_has_student_record_permission`: resolves a health visit or vaccination to its student and delegates to `web_has_student_permission`. It therefore inherits the missing first-login gate. Its record lookup should also be reviewed for school scoping and non-enumerating error behavior as a separate defense-in-depth item.

**Conclusion:** The permission engine is doing meaningful role, override, assignment, and tenant-scope work for normal sessions, but it has no shared first-login condition. Adding a gate only to the frontend or only to `rpc_web_bootstrap` would leave all RPCs that call these helpers exposed to the same policy gap. The gate must be inside the shared server-side authorization path, and direct RPCs that do not use the helpers must also be updated.

### Student / Health data handling boundary

The inspected student list RPC returns student and parent contact attributes (including parent phone, email, and Telegram ID) in its JSON result. The health profile RPC returns blood type, allergies, medical conditions, medications, emergency contact, doctor details, and health notes, along with vaccination and visit history. These are sensitive data classes. This audit read only function definitions; it did not query student/parent rows or retrieve photos. Runtime tests must use synthetic data and assert no data is returned when first-login is required.


### Billing candidate review — 2026-11-02

The corrected Billing bucket contains **11** definitions: two private-purpose session helpers and nine business RPCs.

- `public._billing_session(p_session_token)` is `SECURITY DEFINER`, EXECUTE limited to `postgres` and `service_role`; it validates an unexpired session, active teacher, and teacher/session school + role parity.
- `public._billing_admin_session(p_session_token)` has the same ACL and session checks, with an additional `admin` / `super_admin` role restriction.
- Neither helper checks `must_change_password`. They are not directly callable by anon/authenticated based on the inspected ACL, but the public business RPCs call them.
- The nine business RPCs are `SECURITY DEFINER` and grant EXECUTE to `anon`, `authenticated`, and `service_role`; all accept the session token and rely on the helpers and/or permission functions.

Observed operation controls:
- Fee item create/update/deactivate use the admin-session helper and constrain rows by the helper-returned school.
- Invoice create validates same-school student and term, line-item shape/amounts, and billing write/class-write permission.
- Invoice delete blocks deletion when payment history exists and checks billing write/class-write permission.
- Payment record locks the same-school invoice, checks billing write/class-write permission, prevents payment above outstanding balance, recalculates invoice, and writes an audit event.
- Payment delete resolves the payment through a same-school invoice, checks billing write/class-write permission, recalculates invoice, and writes an audit event.
- Billing summary, fee-item list, invoice detail, and invoice list apply role/permission checks and school filters. Invoice list returns an empty set when no class/global view permission matches rather than returning unrestricted rows.

**First-login disposition:** The billing session helpers and business RPCs do not enforce the first-login flag. A first-login teacher with the relevant ordinary billing permission can still pass the existing billing checks; an admin with the flag set can still pass the admin-session helper and access fee-item management. This requires the common gate in the helper chain and direct RPC paths.

**ACL distinction:** The two billing session helpers are not anon/authenticated executable; the nine business RPCs are. Do not confuse the internal helper ACL with the public PostgREST reachability of the business RPCs.


### Admin / teacher-administration review — 2026-11-02

The corrected Admin bucket contains 12 public teacher-session candidates. The inspected functions are SECURITY DEFINER and grant EXECUTE to anon, authenticated, and service_role. Nine do not reference must_change_password; three reference it only while initializing or resetting the target teacher account.

Observed controls:
- Teacher and invite listing validates an active admin/super_admin session and limits results to the acting admin's school.
- Invite and teacher creation validate the acting admin role and school. New teacher records are initialized with must_change_password=true.
- The teacher credential-reset path validates the acting admin and target teacher's school/role, updates the target credential, sets the target flag true, and revokes the target's existing sessions.
- Teacher activation/deactivation, ID-card issue/revocation, login-name changes, and profile changes validate an active admin session and apply school/role constraints as applicable.

**Actor-vs-target distinction:** The flag references in create/reset functions set the target teacher's first-login state. They do not verify whether the acting admin has completed their own required password change. An admin whose own flag is true can still pass current admin session/role checks and invoke teacher/invite management operations, subject to each function's other role checks.

**Disposition:** All 12 candidates need the shared gate applied to the acting admin session. Preserve target-account initialization/reset behavior when designing remediation. Public RPC ACLs mean UI role visibility is not a security boundary.


### Admissions / School Website review — 2026-11-02

The corrected Admissions bucket contains **11** teacher-session candidates by the inventory's RPC-name grouping. Definition review covered the standard admissions CRUD/conversion functions, school-website authorization/review functions, and admission-photo authorization functions.

Observed controls:
- Standard admission create/update/delete and status changes use `admissions.manage`; detail/list reads use `admissions.view`; admission conversion uses `admissions.manage` and checks the admission belongs to the actor's session school.
- Admission-photo read/upload authorization uses the relevant admission permission, validates active teacher/session and active school, and constrains the admission row to the resolved school. Photo-read additionally validates the stored object path against the admission-specific school/path prefix and allowed filename shape.
- School Website authorization validates active teacher/session school and role parity, then checks `website.manage`; it separately reports admission-review and publish permissions.
- School Website admission listing and status updates validate the active session, require `website.admissions.review`, and constrain application reads/updates to the session school. Listing uses bounded pagination; status update uses row locking, optimistic updated_at matching, and allowed status transitions.

Sensitive data exposure:
- Standard admission detail/list returns applicant and guardian identity/contact fields, date of birth, notes, and photo reference.
- School Website admission listing returns applicant and guardian contact details, date of birth, prior-school/contact preference, and message.
- Conversion copies admission and guardian fields into the student record.

**First-login disposition:** These permission checks and school boundaries do not check the actor's first-login flag. A first-login admin or admissions-authorized staff session can still read or manage admission records, review website applications, authorize admission photo operations, or convert an application into a student record, subject to the existing role/permission rules. These paths must be blocked by the shared gate before any read, object authorization, or mutation.

**Implementation caution:** Keep the existing school/path validation, application state-transition checks, optimistic concurrency, and permission separation intact when adding the first-login gate. Do not broaden website review permission into general admissions management.


### Academics / assessments / daily reports review — 2026-11-02

**Scope and inventory reconciliation:** Read-only inspection of live PostgreSQL function definitions, SECURITY DEFINER status, and EXECUTE ACLs. The current domain inventory labels 17 candidates as Academics. This pass retrieved and semantically classified 14 named functions in the assessment, grade, subject, term, report-card, and daily-report families. The remaining three candidates are not yet mapped to exact function signatures and are intentionally left open; this section does not claim the 17-function bucket is complete.

#### Functions inspected

| Function | Main operation | First-login reference | EXECUTE posture |
|---|---|---:|---|
| `rpc_add_subject` | Create school subject | No | authenticated, service_role |
| `rpc_add_term` | Create term / set current term | No | authenticated, service_role |
| `rpc_create_assessment` | Create assessment | No | anon, authenticated, service_role |
| `rpc_delete_assessment` | Delete assessment | No | anon, authenticated, service_role |
| `rpc_get_assessments` | List assessments | No | anon, authenticated, service_role |
| `rpc_get_daily_reports` | Read daily reports | No | anon, authenticated, service_role |
| `rpc_get_grades` | Read grades | No | anon, authenticated, service_role |
| `rpc_get_report_card` | Build class report cards | No | anon, authenticated, service_role |
| `rpc_get_subjects` | Read subject catalog | No | anon, authenticated, service_role |
| `rpc_get_terms` | Read term catalog | No | anon, authenticated, service_role |
| `rpc_save_daily_report` | Replace/create daily report | No | anon, authenticated, service_role |
| `rpc_save_grades` | Insert/update assessment grades | No | anon, authenticated, service_role |
| `rpc_update_daily_report` | Update daily report | No | anon, authenticated, service_role |
| `rpc_delete_daily_report` | Delete daily report | No | anon, authenticated, service_role |

All 14 inspected functions are `SECURITY DEFINER`. The two catalog-write functions (`rpc_add_subject`, `rpc_add_term`) have narrower ACLs than the other 12: the inspected ACL grants EXECUTE to `authenticated` and `service_role`, not `anon`. The other 12 are directly reachable through anon/authenticated PostgREST EXECUTE and must enforce all actor authorization internally.

#### Authorization and tenant-scope controls observed

- Assessment create/read/delete and grade read/write resolve the actor's active teacher session and use `private.web_has_permission` with assessment-specific permission keys and class/subject scope.
- Assessment reads and writes constrain assessment rows by the session school. Grade reads constrain the grade rows by session school and assessment ID. Grade writes validate that every target student is active, in the same school, and in the assessment class before writing.
- Grade writes reject empty/non-array payloads, duplicate student entries, invalid numeric scores, scores outside the assessment maximum, and comments longer than 500 characters. Validation is performed before the write loop; writes use an assessment/student conflict target and emit an audit-log event.
- Assessment creation validates title/class/subject presence, positive maximum score, weight range, time ordering, same-school term and active subject, and existence of active students in the selected class. It writes an audit event.
- Assessment deletion first resolves the assessment inside the actor's school, checks `assessment.delete` for its class/subject, deletes only the same-school assessment, and emits an audit event.
- Subject/term reads require an active school and teacher session, call `academics.catalog.view`, and filter catalog rows by session school.
- Daily-report reads clamp the requested lookback to 0–365 days, filter rows to the session school, and apply `daily_report.view` per report class.
- Daily-report create/update/delete resolve records/students within the session school and use `daily_report.edit` or `daily_report.delete` on the resolved class. Mutations emit audit-log events.

These controls are meaningful for normal sessions and help prevent cross-school access. They do not replace the first-login gate: the shared permission helper and each of the 14 inspected definitions omit a direct `must_change_password` check. In particular, the catalog-write functions perform their own session/role checks rather than calling the shared permission helper, so a remediation limited to that helper would not cover them.

#### Additional correctness and hardening observations

1. **Catalog writes bypass the permission-key model.** `rpc_add_subject` and `rpc_add_term` rely on an active session plus an `admin` / `super_admin` role test rather than a dedicated permission check. Their ACL is narrower than the other functions, but direct authenticated callers still reach these role-only checks. Decide whether the canonical permission model requires explicit catalog-management permissions and align manual UI and RPC behavior.
2. **Current-term update needs concurrency and invariant tests.** `rpc_add_term` clears `is_current` for the school before inserting the new term when requested. Verify a database constraint or transaction-safe invariant guarantees at most one current term per school under concurrent requests. Also validate term date ordering, academic-year/name uniqueness, and term-order constraints at the database boundary.
3. **Subject display-order allocation can race.** `rpc_add_subject` computes `max(display_order)+1` before insert. Concurrent admin requests may choose the same order unless a unique constraint, lock, or safe allocation strategy exists. Inspect constraints and test concurrent creation.
4. **Daily-report save is destructive replacement.** `rpc_save_daily_report` deletes the existing same-school student/date row and inserts a new row. The function call is transactionally atomic, but the behavior can replace the prior report rather than update it. Confirm this is the intended product contract, test concurrent saves, and consider a deterministic upsert with a unique key plus optimistic versioning if preserving prior edits matters.
5. **Client-supplied report name is not authoritative.** `rpc_save_daily_report` resolves the student and class from the same-school student row, but persists the caller-supplied `p_name_en`. Prefer deriving the displayed name from the canonical student record or validating equality to prevent inconsistent report identity.
6. **Daily-report field validation is light.** Meal, mood, behaviour note, and nap duration are written with limited validation. Define allowed values and numeric/text bounds; reject negative nap duration and unexpected enum-like values server-side.
7. **Report-card NULL term semantics need clarification.** `rpc_get_report_card` permits a NULL term ID but its aggregate filters with `a.term_id = p_term_id`; SQL equality to NULL matches no rows. Either require a term ID or explicitly implement the intended all-term behavior. Do not silently assume NULL means all terms.
8. **Assessment list filters are optional.** `rpc_get_assessments` allows NULL class/subject/term filters. Its permission helper remains the primary guard and rows are school-scoped, but verify that a teacher with global assessment-view scope is intentionally allowed to list all assessments in that school.
9. **Daily-report read session parity is indirect.** `rpc_get_daily_reports` initially joins teacher ID and school ID but does not include role parity in that first lookup; it subsequently calls `private.web_has_permission`, which validates session/teacher role parity before including each row. Preserve that helper dependency or make the direct session lookup equally strict to avoid accidental future bypass if the helper call is refactored.

#### First-login disposition

All 14 inspected functions omit `must_change_password`. Twelve use the shared permission helper directly or indirectly; two catalog-write functions rely on their own active-session/admin-role checks. Therefore a first-login session can pass the currently inspected Academics authorization paths, subject to ordinary permission/role checks. A first-login gate must cover both the shared helper-mediated operations and direct session/role-only catalog mutations.

#### Remaining verification before closing Academics

- Map the remaining three of the 17 inventory candidates to exact signatures and inspect their definitions/ACLs.
- Reconcile all Academics frontend callers against these live RPC signatures and canonical AI action registry; this pass has not established caller parity.
- Inspect table constraints/indexes for current-term uniqueness, subject display order, assessment/grade uniqueness, and daily-report student/date uniqueness.
- Run disposable-database synthetic tests for cross-school class/subject/term/student IDs, teacher-vs-admin roles, first-login-required sessions, NULL report-card term, concurrent term/subject creation, duplicate grade payloads, concurrent daily-report saves, and failure atomicity.
- Do not run these tests against production data or invoke business RPCs using real sessions.

**Disposition:** Academics remains **in progress / not approved**. The first-login gate gap is confirmed for all 14 functions inspected. Existing tenant and permission checks are positive controls, not evidence that the first-login boundary or all concurrency/data-integrity invariants are complete. No frontend code, database object, production data, migration, Edge Function, or n8n workflow was changed in this review.


### AI registry / confirmation / execution RPC review — 2026-11-02

**Scope:** Read-only inspection of the live AI RPC definitions, overloads, ACLs, and the two backing state tables' columns, indexes, constraints, and RLS metadata. Seven logical RPC endpoints were reviewed across eight signatures (the execution-authorize endpoint has two overloads). No AI action was dispatched and no confirmation/idempotency rows were read or written.

#### RPC inventory and first-login gate

| Logical RPC | Signatures reviewed | First-login check | EXECUTE ACL |
|---|---:|---:|---|
| `rpc_ai_registry_lookup` | 1 | Yes, in private helper | anon, authenticated, service_role |
| `rpc_ai_execution_authorize` | 2 overloads | Yes, both overloads | anon, authenticated, service_role |
| `rpc_ai_confirmation_create` | 1 | No | anon, authenticated, service_role |
| `rpc_ai_confirmation_consume` | 1 | No | anon, authenticated, service_role |
| `rpc_ai_confirmation_cancel` | 1 | No | anon, authenticated, service_role |
| `rpc_ai_execution_reserve` | 1 | No | anon, authenticated, service_role |
| `rpc_ai_execution_complete` | 1 | No | anon, authenticated, service_role |

All reviewed public AI RPC definitions are `SECURITY DEFINER`. All seven logical endpoints have public anon/authenticated EXECUTE grants. The private registry helper is also `SECURITY DEFINER`; the public lookup wrapper calls it.

#### Positive controls confirmed

- The private registry lookup validates an unexpired session, exact teacher/session school and role parity, active teacher, active school, and `COALESCE(must_change_password,false)=false` before returning an active registry entry.
- Both `rpc_ai_execution_authorize` overloads independently validate the active teacher/session school and role parity and reject a teacher whose `must_change_password` flag is true.
- The seven-argument authorize overload is a preflight only: a caller-supplied `p_confirmed=true` is rejected as `confirmation_proof_required`. It validates the action/RPC pair against the active canonical registry, rejects internal/invalid RPC names and multi-action-denied classifications, verifies the permission key and scope contract, checks the current permission, and does not authorize a confirmation-required action for execution.
- The ten-argument authorize overload requires a confirmation ID, 64-character action digest, deterministic execution idempotency key, and `p_confirmed=true`. It locks the confirmation row, binds it to the current session/teacher/school, verifies consumed/not-cancelled/not-expired state, exact action/RPC/digest/risk, and the stored class/subject scope. It re-checks current permission immediately before atomically claiming execution authorization. A matching authorization retry can replay with the same idempotency key.
- Confirmation create limits expiry to at most five minutes, binds the record to a hash of the current session token plus teacher and school, cancels prior active pending confirmations for that session, and inserts the new record. A partial unique index on `session_id` for unconsumed/uncancelled records enforces at most one active pending confirmation per session, including concurrent create attempts.
- Confirmation consume locks the target row and checks session/teacher/school binding, action digest, consumed/cancelled state, and expiry before atomically setting `consumed_at`. Cancel updates only the current session/teacher/school's matching unconsumed, uncancelled confirmation.
- The backing `ai_confirmation_pending` table has RLS enabled, no user policies, a primary key on confirmation ID, a check preventing simultaneous consumed and cancelled timestamps, and the partial unique active-session index. The private idempotency table also has RLS enabled and a primary key on idempotency key. Neither table has FORCE ROW LEVEL SECURITY; the reviewed SECURITY DEFINER functions execute as their owner, so the table RLS setting is not itself a substitute for the function-level authorization checks.

#### Confirmed first-login gaps

- `rpc_ai_confirmation_create`, `rpc_ai_confirmation_consume`, and `rpc_ai_confirmation_cancel` validate active session/teacher/school binding but do not check `must_change_password`.
- `rpc_ai_execution_reserve` and `rpc_ai_execution_complete` validate session/teacher/school binding but do not check `must_change_password`.
- Therefore the registry lookup and authorization gates correctly block first-login-required teachers from obtaining AI execution authorization, but the confirmation lifecycle and idempotency bookkeeping endpoints remain directly callable by those sessions. Treat this as a narrower AI control-plane first-login gap, not evidence that the business action can pass the execution authorization gate.

#### High-priority execution-integrity finding — completion can be forged

The live `rpc_ai_execution_reserve` accepts caller-supplied action, resolved RPC, digest, correlation ID, and idempotency key after session validation. It does not independently validate the action/RPC against the canonical registry or require an execution-authorization proof.

The live `rpc_ai_execution_complete` then:
- finds a `reserved` idempotency row scoped to the caller's hashed session, teacher, and school;
- accepts caller-supplied `p_success` and arbitrary `p_result`;
- changes the row to `completed` or `failed`;
- writes an AI audit-log event containing the supplied result; and
- returns the resulting status.

It does **not** verify a linked confirmation ID, `execution_authorized_at`, a deterministic execution proof, or evidence that the resolved business RPC actually ran. Both reserve and complete are granted to `anon` and `authenticated` in the inspected ACL. A caller can therefore reserve an arbitrary key/action for their own session and then directly mark it completed with a fabricated result/audit event. This does not itself execute the target business RPC or establish cross-school access, but it can corrupt AI execution status, completion reporting, and audit evidence. Do not treat a `completed` row or its result JSON as proof that a business action succeeded until this path is closed.

**Required remediation direction (not implemented):**
1. Restrict reserve/complete to a trusted server-side caller (for example, service_role only) if browser clients do not need them. If a client-facing path is required, put a trusted server-side dispatcher between the client and these state transitions.
2. Bind completion to a previously authorized execution record and its exact action/RPC/digest/confirmation/idempotency proof. A client must not be able to choose the terminal status or authoritative result payload.
3. Ensure the business RPC's actual result is captured by the trusted dispatcher, and only then mark the execution completed. Preserve idempotent replay without allowing fabricated completion.
4. Apply the shared first-login restriction to confirmation and bookkeeping endpoints, or make their access available only to the trusted execution service where policy permits.
5. Reconcile every frontend/service caller and canonical action registry entry before changing ACLs; do not break existing manual/AI parity or confirmed-action retries.

#### Remaining verification

- Reconcile the seven logical endpoints and both authorize overloads against all frontend and service-role callers. The GitHub code-search connector returned no matches for the exact completion RPC symbol, so caller parity is **not verified** by this pass.
- Verify whether any trusted Edge Function or backend dispatcher currently performs completion after the business RPC; do not infer that it does from the existence of the completion function.
- Build disposable-database tests for direct anon/authenticated reserve+complete attempts, forged result/status, mismatched session/teacher/school, first-login-required sessions, confirmation replay, expiry boundary, concurrent create/consume/authorize, permission revocation between confirmation and execution, and idempotency-key collision.
- Assert that no test path can report a successful business action unless the trusted dispatcher observed the actual target RPC result.
- No production calls, real session tokens, AI actions, mutations, migrations, ACL changes, frontend changes, or n8n workflow operations were performed.

**Disposition:** Registry lookup and both execution-authorization overloads show strong first-login, registry, scope, permission-recheck, confirmation, and replay controls. Confirmation lifecycle and reserve/complete still have first-login gaps. More importantly, public reserve/complete expose an execution-integrity weakness that can fabricate completion/audit status without executing the business RPC. AI domain remains **in progress / not approved** pending caller reconciliation and trusted completion design.


### Auth / teacher session lifecycle review — 2026-11-02

**Scope:** Read-only inspection of the live teacher login/session RPC definitions and password-hash helper. Login route and Google Edge Function observations from the earlier sections remain in force; this pass focuses on bootstrap, session verification/logout, password change, and the exact credential/session creation behavior. No login attempts, real session-token use, or credential changes were performed.

#### Session and login behavior confirmed

- `rpc_email_login`, `rpc_teacher_login`, `rpc_teacher_login_by_login_name`, and `rpc_teacher_web_login` are `SECURITY DEFINER` and executable by `anon`, `authenticated`, and `service_role`. Each successful path creates a random 32-byte web-session token, stores it in `app_web_sessions`, and returns `must_change_password`; none blocks session creation when the flag is true.
- `rpc_teacher_card_login_start` is also `SECURITY DEFINER` and publicly executable. It validates the card-token hash, card revocation/expiry, active teacher, and school relationship; then creates a random 32-byte challenge, stores only its SHA-256 hash with a two-minute expiry, and returns the raw challenge once.
- `rpc_teacher_web_login` locks the challenge row, rejects missing/expired/consumed challenges, validates the teacher password, atomically consumes the challenge on success, and creates the web session. A failed password check does not consume the challenge or increment a database attempt counter. This remains an abuse-control gap alongside the absence of rate limiting documented above.
- `rpc_email_login` returns a distinct `inactive` error for an inactive account, while the other inspected password routes use generic credential failure responses. This can reveal account status to unauthenticated callers.
- Login/session functions reviewed here are all `SECURITY DEFINER`; the login and challenge RPCs have anon/authenticated EXECUTE. Direct RPC reachability therefore needs the same server-side controls as the UI.

#### Bootstrap and session verification

- `rpc_web_bootstrap` validates an unexpired session, active teacher, and exact session/teacher school and role parity. It then returns teacher profile attributes (including email and Telegram ID), school name/config, school classes, teacher class/subject assignments, effective permissions, and UI preferences. It refreshes the session expiry to 30 days.
- The bootstrap definition does not check `must_change_password` and does not require the school row to be active before returning school configuration and the rest of the bootstrap payload. The earlier first-login finding is therefore confirmed for this path; inactive-school handling is an additional hardening item.
- `rpc_web_session_verify` checks session expiry, active teacher, and school/role parity and returns the `must_change_password` value. It does not reject a first-login-required session and refreshes expiry to 30 days before returning success.
- `rpc_web_logout` deletes only the row matching the supplied session token and returns success. It does not need a first-login gate; logout must remain available during the restricted first-login state. Its public EXECUTE posture means it should continue to be a narrowly scoped exact-token deletion and must never accept a teacher/school selector in place of the token.

#### Password-change behavior and password-hash helper

- `rpc_change_password` validates the live session, active teacher, and exact session/teacher school and role parity.
- When `must_change_password=true`, the function intentionally does not require the old password; otherwise it verifies the old password hash before allowing the change. On success it hashes the new password, clears the first-login flag, and updates `password_changed_at`.
- The shared `_scms_hash_password(text)` helper is not SECURITY DEFINER and its inspected EXECUTE ACL is limited to `postgres` and `service_role`. It rejects passwords shorter than six characters and hashes with bcrypt `gen_salt('bf', 10)`.
- **Volatility metadata defect:** `_scms_hash_password` is declared `IMMUTABLE` even though it calls `gen_salt`, which intentionally produces a fresh random salt. A function with random output must not be declared immutable; the volatility declaration should be corrected to `VOLATILE` (or left at the appropriate default) after reviewing all callers and migration history. This is a confirmed function-metadata correctness issue, not evidence that current hashes are identical.
- **Weak password policy:** the shared helper enforces only a six-character minimum. It does not enforce a stronger length floor, maximum length, breached-password blocklist, or complexity/passphrase policy. Define a policy that is compatible with existing accounts and UX, and enforce it server-side in one shared helper.
- The inspected password-change function does not revoke other active sessions after a successful password change. Determine whether all other sessions should be invalidated (especially after first-login or credential recovery) while preserving the current session long enough to complete the flow.

#### Disposition and required follow-up

- First-login is still not a server-side boundary at login, session verify, or bootstrap. Only the explicit AI registry/authorization path currently blocks it; ordinary app bootstrap and many business RPCs remain reachable.
- Preserve a narrow first-login allowlist: password change, logout, and the minimum response needed to render the password-change screen. Do not return full bootstrap profile, school config, assignments, or permissions before the password change is complete.
- Add an explicit active-school check to bootstrap and review all session refresh paths so a first-login-required or inactive-school session does not receive a general 30-day renewal.
- Correct password-helper volatility, agree a secure password policy, and test password-change concurrency/session revocation behavior in a disposable database.
- Reconcile frontend caller paths for every login method and ensure the current email/Google success handler routes first-login users to password change before calling general app bootstrap.
- Runtime tests remain unexecuted. No production session, credential, RPC state, table row, migration, Edge Function, ACL, frontend code, or n8n workflow was changed.

**Disposition:** Auth / teacher session review confirms the first-login bypass at bootstrap/session verification, a 30-day renewal while the flag is true, a six-character-only password policy, and an incorrectly immutable password-hash helper that generates random salts. The password-change route remains the intended first-login escape hatch, but its policy and session-revocation semantics require hardening. Domain remains **in progress / not approved**.


### Attendance RPC review — 2026-11-02

**Scope:** Read-only inspection of the live Attendance RPC definitions, overload signatures, SECURITY DEFINER status, and EXECUTE ACLs. Three logical RPC names resolve to five signatures. No attendance rows or audit-log records were read or changed.

#### Inventory

| Logical RPC / signature | First-login reference | EXECUTE ACL | Disposition |
|---|---:|---|---|
| `rpc_get_attendance(text,integer)` | No | anon, authenticated, service_role | Session-bound read |
| `rpc_get_attendance_audit(text,text,date,date,integer)` | No | anon, authenticated, service_role | Session-bound admin audit read |
| `rpc_save_attendance(text,text,date,jsonb)` | No | anon, authenticated, service_role | Session-bound write |
| `rpc_save_attendance(text,text,date,text,jsonb)` | No | service_role only (plus postgres) | Legacy privileged write |
| `rpc_save_attendance(text,text,text,text,jsonb)` | No | service_role only (plus postgres) | Legacy privileged upsert |

All five definitions are `SECURITY DEFINER`. The three session-bound signatures accept a teacher session token and enforce application-level checks. The two legacy signatures do not accept a session token and must be treated as privileged service-role interfaces, not teacher-facing RPCs.

#### Session-bound controls

- `rpc_get_attendance` validates an unexpired session, active teacher, and exact teacher/session school and role parity. It clamps lookback to 0–365 days and constrains attendance rows to the session school. Admin/super_admin roles bypass per-class `attendance.view`; other roles must pass the class-scoped permission helper.
- `rpc_get_attendance_audit` validates session/teacher school and role parity, active teacher, and active school. It requires admin/super_admin plus `attendance.audit.view`, rejects inverted date ranges, clamps the limit to 1–100, and filters audit rows by the session school, web source, and exact `attendance.save` action.
- The session-bound `rpc_save_attendance` validates session/teacher school and role parity, active teacher, nonblank class, `attendance.edit` permission, non-null date, array payload, nonempty records, unique student IDs, object shape, allowed status codes (`P/A/L/T/S/E/H`), note length <=200, and active student membership in the session school/class. It derives `name_en` from the same-school student row, writes with the session teacher identity, and inserts an attendance audit event.
- The session-bound save deletes existing attendance rows for the same school/class/date and inserts the submitted set. The function call is transactionally atomic, but the business behavior is full-day replacement rather than per-student upsert. Confirm that this is intended, and test concurrent saves and preservation of previously recorded rows.

**First-login disposition:** All three session-bound functions omit `must_change_password`. The read and write paths therefore inherit the same missing first-login boundary. The admin read bypass is role-based and school-scoped; it does not substitute for first-login enforcement.

#### Legacy service-role overloads — privileged caller risk

1. `rpc_save_attendance(p_school_id,p_class,p_date,p_teacher_tg,p_records)` deletes all rows for the caller-supplied school/class/date and inserts every record from the supplied JSON array. It does not validate a teacher session, verify the school/class/teacher relationship, validate student membership, constrain status values, or emit an audit event in the inspected body.
2. `rpc_save_attendance(p_school_id,p_teacher_id,p_class,p_date,p_records)` accepts caller-supplied school and teacher IDs and upserts records by `(school_id, student_id, date)`. It does not validate the teacher's active status/school, student membership, class assignment, or status values in the inspected body.

The inspected ACL for both overloads is limited to `postgres` and `service_role`; anon/authenticated do not have EXECUTE. This materially narrows direct exposure, but service_role is highly privileged and the functions are SECURITY DEFINER. Their safety depends on the trusted caller validating the actor, school, class, student set, and allowed attendance state before invocation.

**Caller trace limitation:** The live Supabase Edge Function inventory returned five active functions (Google login, parent Google login, school asset upload, student-photo signed URLs, and admission-photo signed URLs); none is an Attendance-named Edge Function. GitHub code search for the exact `save_attendance` symbol returned no matches. This does not prove that no external trusted backend, Telegram bot, scheduled process, or other service-role caller exists. The two legacy overloads remain **caller-unverified** and must not be revoked or changed until all service-role call paths are traced.

#### Required follow-up

- Trace every service-role caller of both legacy overload signatures, including any external bot/automation path, and verify that the caller binds the actor and school from trusted authentication rather than client-supplied IDs.
- If no legitimate caller remains, plan a controlled deprecation/removal after verifying production usage and migration history. If callers remain, replace the trust boundary with a narrowly authenticated server-side contract and add server-side validation/audit events.
- Add disposable-database tests for cross-school student IDs, mismatched teacher/school, inactive teachers/students, invalid status values, malformed/duplicate payloads, class/date replacement, concurrent saves, and failure atomicity.
- Apply the shared first-login gate to the three session-bound Attendance functions while preserving the legitimate password-change/logout allowlist.
- Reconcile the session-bound overload with frontend callers and the canonical AI action registry before any implementation change.

**Disposition:** Attendance is **in progress / not approved**. The session-bound paths have useful school/class/permission checks but no first-login gate. The two service-role-only overloads have broad caller-controlled mutation semantics; their direct ACL is restricted, but their trusted caller chain has not been established. No production changes or RPC executions were performed.


### Library RPC review — 2026-11-02

**Scope:** Read-only review of seven live Library RPC definitions, SECURITY DEFINER status, EXECUTE ACLs, and the book/checkout table columns, indexes, and check/foreign-key constraint metadata. No library book or checkout rows were read or changed.

#### Function inventory

All seven functions are `SECURITY DEFINER`, have anon/authenticated/service_role EXECUTE, and omit `must_change_password`.

| Function | Operation | Main authorization |
|---|---|---|
| `rpc_get_books` | Read book catalog and availability counts | `library.view` |
| `rpc_get_book_checkouts` | Read checkout history for a book | `library.view` |
| `rpc_add_book` | Add a book | `library.manage` |
| `rpc_update_book` | Update book metadata/copy count | `library.manage` |
| `rpc_delete_book` | Delete a book | `library.manage` |
| `rpc_checkout_book` | Check out a copy to a student | `library.manage` |
| `rpc_return_book` | Mark a checkout returned and increment availability | `library.manage` |

The functions resolve the actor's session school and use the shared permission helper before the business operation. The helper supplies the stricter active-teacher and session/teacher school/role validation; several Library definitions' initial teacher join checks only teacher ID, so the helper dependency must remain in place or the direct lookup must be hardened equivalently.

#### Positive controls observed

- Book list is filtered to the actor's session school; the open-checkout count is aggregated by book ID.
- Checkout history is filtered to the session school and selected book; the function returns a limited set of checkout/student fields rather than the full checkout row.
- Book creation derives school ID from the session, requires `library.manage`, requires a title, and initializes total/available copies from a nonnegative value.
- Checkout locks the same-school book row with `FOR UPDATE`, checks available copies, checks that the student belongs to the session school, inserts the checkout, and decrements availability. The row lock serializes concurrent checkout attempts for the same book.
- Return updates only an unreturned checkout belonging to the session school, then increments the associated book's available count.
- Delete is scoped to the session school and refuses deletion when active checkouts exist.
- Table metadata confirms primary keys on book ID and checkout ID, foreign keys for school/book/student/creator references, and nonnegative check constraints on `total_copies` and `available_copies`.

#### Findings and hardening items

1. **First-login gate absent:** All seven functions omit `must_change_password`. A first-login-required teacher who has `library.view` or `library.manage` can still reach these read/write paths through the current helper, which does not enforce first-login.
2. **Cross-school existence side channel in delete:** `rpc_delete_book` counts active checkouts by `book_id` without filtering by the session school before attempting the school-scoped delete. Since book IDs are globally primary-keyed, a caller with Library management permission may distinguish a foreign book ID with active checkouts (`has_active_checkouts`) from one without, before the scoped delete returns not found. Scope the checkout count to `school_id=v_sess.school_id` and verify non-enumerating error behavior.
3. **Inactive student checkout:** `rpc_checkout_book` checks that the student ID belongs to the same school but does not require `students.status='Active'`. Confirm whether historical/inactive students may borrow; if not, add an active-status check before inserting.
4. **Checkout-history join should include tenant key:** `rpc_get_book_checkouts` joins students by `student_id` while the checkout rows are filtered by school. Add `st.school_id=c.school_id` to make the tenant relationship explicit and robust even if student-ID uniqueness assumptions change.
5. **Copy-count invariant:** `rpc_update_book` recalculates available copies as `greatest(new_total - active_checkouts, 0)`. The table checks prevent negative totals/availability, but the function can still set `total_copies` below the number already checked out. Decide whether that state is valid; otherwise reject reductions below active checkout count. Add concurrency tests around checkout and copy-count updates.
6. **Delete with returned history:** The function blocks only active checkouts. The table has a foreign key from checkout to book; verify the FK delete rule and expected behavior when a book has only returned checkout history. If history is intended to be retained, prefer an archive/soft-delete state rather than a hard delete; otherwise return a controlled error rather than an uncaught FK failure.
7. **Auditability:** The inspected Library create/update/delete/checkout/return functions do not write an audit-log event. Decide whether inventory and student borrowing mutations require actor-attributed audit events, especially for dispute resolution and inventory reconciliation.
8. **Date/input policy:** Checkout due date and notes are caller-supplied with no visible date-order or text-length validation in the inspected body. Define server-side rules for due date, notes, and maximum checkout duration.
9. **Cross-school integrity at table boundary:** The tables have individual school/book/student foreign keys, but the reviewed function logic is the main place binding the book, student, and checkout to the same school. Add disposable tests and consider composite tenant-aware constraints where the schema supports them.

#### Runtime and caller verification still required

- Run synthetic two-school tests for guessed foreign book IDs, checkout-history joins, inactive students, returned-history deletion, and mismatched school/book/student relationships.
- Run concurrency tests for simultaneous checkout, return, copy-count updates, and delete-vs-checkout races.
- Reconcile every frontend caller and canonical AI action registry mapping for these seven functions. No production RPC was invoked and no frontend caller parity is claimed by this pass.
- Apply the shared first-login gate before any Library read or mutation, without weakening the existing school/permission checks.

**Disposition:** Library is **in progress / not approved**. The shared permission model and school filters provide useful controls, but first-login remains unguarded, and the delete side channel plus data-integrity/auditability items require resolution. No production changes or data access occurred.


### Transport / student-route RPC review — 2026-11-02

**Scope:** Read-only inspection of eight live Transport-related RPC definitions (the earlier 182-function inventory's five-item Transport bucket is a heuristic name grouping and does not align one-to-one with this broader route/assignment name search). SECURITY DEFINER status, EXECUTE ACLs, first-login references, and key index metadata were reviewed. No student transport rows or photos were accessed.

#### Function inventory

All eight functions are `SECURITY DEFINER`, grant EXECUTE to anon/authenticated/service_role, and omit `must_change_password`.

| Function | Operation | Authorization |
|---|---|---|
| `rpc_get_routes` | List routes | `transport.view` |
| `rpc_get_route_detail` | Read route + assigned students | `transport.view` |
| `rpc_add_route` | Create route | `transport.manage` |
| `rpc_update_route` | Update route metadata | `transport.manage` |
| `rpc_delete_route` | Delete route | `transport.manage` |
| `rpc_assign_student_transport` | Assign student to route | `students.edit` via student helper |
| `rpc_get_student_transport` | Read one student's transport assignment | `students.view` via student helper |
| `rpc_remove_student_transport` | Remove student assignment | `students.edit` via student helper |

#### Positive controls observed

- Route list/detail and route create/update/delete derive school scope from the session and constrain route rows by the actor's school. Route CRUD uses the shared `transport.view` / `transport.manage` permission helper.
- Student assignment/get/remove use the student permission helper, which resolves the student against the actor's school and applies class/role/assignment checks. Assignment also validates that the route belongs to the actor's session school.
- Student assignment uses a primary key on `student_transport.student_id` and an upsert, enforcing one active transport-assignment row per student at the table level.
- Route detail filters assignment rows by the session school and returns only selected student/route fields. No student photo was retrieved; the function definition includes a `photo_url` field in its JSON response.
- Route CRUD and student assignment functions do not accept arbitrary caller-supplied school IDs; school scope is resolved from the session.

#### First-login and data-protection findings

- All eight definitions omit `must_change_password`. The shared route permission helper and student permission helper do not enforce first-login. A first-login-required teacher with the relevant transport/student permission can therefore access route and student transport data or mutate assignments.
- Route detail returns student ID, name, class, photo URL reference, pickup stop, pickup time, and dropoff time. This combination reveals a child's routine and location. Keep access tightly scoped to authorized school staff and avoid exposing this payload through broad AI or public endpoints.
- Route list returns driver name, driver phone, vehicle information, notes, and student counts. Driver phone and route notes are sensitive operational information and should remain behind the intended permission boundary.

#### Tenant and integrity hardening items

1. **Explicit tenant join on route detail:** The route-detail aggregation joins `students` by student ID while filtering `student_transport` by school. Add `st.school_id = stt.school_id` to make the tenant relationship explicit and robust.
2. **Explicit tenant scope on route counts:** The route-list aggregate counts `student_transport` rows by route ID without carrying the school ID into the aggregate. Add school ID to the subquery and join on both route ID and school ID to protect against inconsistent legacy rows.
3. **Explicit route tenant join on student assignment read:** `rpc_get_student_transport` left-joins the route by route ID. Add `r.school_id = stt.school_id` so a corrupted or mismatched assignment cannot surface another school's route metadata.
4. **Route deletion with assigned students:** `rpc_delete_route` attempts a hard delete without first checking for active student assignments or returning a domain-specific conflict. Verify the foreign-key delete behavior and define whether route deletion must be blocked or converted to archive/deactivation while assignments exist.
5. **Student active status:** `rpc_assign_student_transport` checks same-school student existence but does not require `students.status='Active'`. Confirm whether inactive students may retain or receive route assignments; reject new assignments to inactive students if that is not intended.
6. **Schedule validation:** Pickup/dropoff times and pickup stop are accepted without visible ordering, allowed-stop, or text-length validation. Define route-specific constraints and enforce them server-side.
7. **Auditability:** The inspected route create/update/delete and student assignment/remove functions do not emit actor-attributed audit events. Add auditable history for route metadata changes and student transport assignment changes, including previous/new route and schedule data where appropriate.
8. **Global permission semantics:** Route list/detail use global transport permissions rather than class-scoped student permission. Confirm this is intentional for transport coordinators and staff; if class-limited roles should only see assigned classes, use a scoped permission contract and filter the returned student set accordingly.

#### Required follow-up

- Run disposable two-school tests for route IDs, student IDs, mismatched `student_transport.school_id`, foreign route metadata, and route counts.
- Test route deletion while students remain assigned; test inactive student assignment and route schedule validation.
- Reconcile all eight functions against frontend callers and canonical AI action registry. No caller parity is established by this source-only pass.
- Apply the shared first-login gate before route metadata, student transport details, or mutations are returned/performed.
- No live student data, student photos, or route records were accessed; no production RPC was executed and no production code/database/n8n changes were made.

**Disposition:** Transport remains **in progress / not approved**. School-scoped permission controls exist, but first-login enforcement is missing and several explicit tenant-join, child-routine privacy, lifecycle, and auditability improvements remain.


### Storage / media authorization and photo RPC review — 2026-11-02

**Scope:** Read-only review of eight photo-related RPC definitions and the live deployed upload/signed-URL Edge Function sources. No Storage objects were listed, downloaded, opened, or modified; no student/admission photos or personal photo data were accessed.

#### RPC inventory and first-login result

All eight photo-related RPC definitions are `SECURITY DEFINER` and omit `must_change_password`.

| Function | Purpose | EXECUTE ACL |
|---|---|---|
| `rpc_authorize_student_photo_read` | Parent/teacher student-photo read authorization | service_role only |
| `rpc_authorize_student_photo_upload` | Teacher student-photo upload authorization | service_role only |
| `rpc_authorize_admission_photo_read` | Admission-photo read authorization | service_role only |
| `rpc_authorize_admission_photo_upload` | Admission-photo upload authorization | service_role only |
| `rpc_set_student_photo` | Store student photo URL | anon, authenticated, service_role |
| `rpc_set_admission_photo` | Store admission photo URL | anon, authenticated, service_role |
| `rpc_set_teacher_photo` | Update current teacher photo URL | anon, authenticated, service_role |
| `rpc_app_set_student_photo` | Telegram/app-session student photo update | service_role only |

The four authorization helpers and `rpc_app_set_student_photo` are service-role-only. The three `rpc_set_*_photo` functions are directly callable by anon/authenticated and must independently enforce their session, tenant, permission, and object-path rules.

#### Positive controls observed

- Student-photo read authorization supports two distinct paths: a parent session bound to the exact student and active school, or a teacher web session with teacher/session school and role parity, active teacher/school, and `students.view` permission.
- Teacher student-photo read authorization verifies that the stored object path begins with the student's school prefix, rejects traversal/encoded traversal patterns, checks canonical student-folder binding, and rejects paths shared with another student's record under its legacy-path compatibility rules.
- Student-photo upload authorization validates an active teacher session and active school, resolves the student within the session school, and requires `students.edit`.
- The app/Telegram student-photo setter requires a linked app session, matching teacher/school/Telegram identity, active teacher/school, and an allowlisted administrative/coordinator role. It validates student ID path characters and constrains the URL path to the expected school/student prefix and UUID image filename, then writes an audit event.
- The public web student-photo setter validates an active teacher session and active school, requires `students.edit`, constrains the path prefix to the current school/student, and updates only the same-school student.
- Live `student-photo-signed-urls` v2 and `admission-photo-signed-urls` v2 handlers use service_role to call the corresponding authorization RPC per requested ID, cap requests at 100 IDs and 32 KiB, return `Cache-Control: private, no-store`, and issue 300-second signed URLs. The handlers omit denied/missing items instead of falling back to another student/admission.
- Live `upload-school-asset` v6 bounds multipart request size, enforces image MIME and JPEG/PNG/WebP signature checks, caps student/admission images at 3 MiB, and calls the student/admission upload authorization RPC before uploading those object types.

#### First-login and endpoint-specific gaps

- Teacher-session photo read/upload authorization still relies on the shared student permission helper, which does not enforce `must_change_password`. A first-login-required teacher with student view/edit permission can therefore pass these photo authorization RPCs.
- The public `rpc_set_student_photo` path also uses the same helper and does not enforce first-login.
- `rpc_set_teacher_photo` validates a live teacher session and same-school row update but does not call a permission helper or validate session/teacher role parity in its own lookup. This may be an intentional self-profile capability, but it should be explicitly documented and retain strict actor/session binding.
- `rpc_set_teacher_photo` does not validate the supplied photo URL's scheme, host, bucket, or path. `rpc_set_student_photo` accepts an arbitrary HTTP(S) host so long as the path matches the student-photo bucket path shape; it does not bind the hostname to the current Supabase project. These public RPCs can therefore persist externally hosted or noncanonical photo URLs unless another layer constrains callers.
- `rpc_app_set_student_photo` uses an app/Telegram session rather than the web first-login flag. It correctly checks linked session, active teacher/school and role allowlist, but the URL regex accepts any subdomain matching `*.supabase.co`, not necessarily this exact project host.
- The public `rpc_set_student_photo` and `rpc_set_teacher_photo` bodies do not emit actor-attributed audit events; the app/Telegram student setter does. Add consistent audit events for photo set/remove operations.
- The admission-photo authorization and setter paths were already covered in the Admissions review; their first-login omission is consistent with this photo-domain inventory.

#### Deployed Edge Function / Storage boundary

- The active upload and signed-URL Edge Functions have `verify_jwt=false`; they implement their own custom session validation. Wildcard CORS is not authentication and must not be counted as a security control.
- `upload-school-asset` v6 performs direct service-role lookups of `app_web_sessions`, `teachers`, and `schools`, but does not check `must_change_password`. Student/admission kinds call the authorization RPCs, which also omit that flag. The logo/cover path checks admin/super_admin role but does not enforce the acting admin's first-login flag. The teacher asset kind has no additional permission-key or self-identity binding in the inspected Edge handler.
- The deployed v6 uploader sets `Cache-Control: public, max-age=31536000, immutable` for every asset kind and returns a public object URL. This conflicts with the private/no-store signed-URL design for student/admission photos.
- Prior live Storage configuration review confirms the `student-photos` bucket is public and has a bucket-wide PUBLIC SELECT policy. Therefore the per-student/per-admission authorization RPCs and signed-URL handlers do not prevent direct public object reads while the bucket remains public. This is a confirmed static privacy exposure configuration; no actual photo was fetched and no runtime disclosure was tested.
- The deployed `upload-school-asset` source differs from repository main, which has conditional private/no-store cache behavior for student/admission photos. The live deployed version remains v6; do not assume repository source changes are deployed.

#### Required remediation sequence (not implemented)

1. Treat student/admission photos as sensitive private objects. Plan a controlled private-bucket migration and remove public SELECT only after mapping every consumer, legacy path, and rollback requirement. This requires explicit approval before production Storage changes.
2. Keep public school branding/gallery assets in a separate public bucket; do not mix them with student/admission photos.
3. Add first-login enforcement to teacher photo authorization and setter paths, while preserving parent-session photo reads and the narrow first-login password-change/logout allowlist.
4. Bind all stored photo URLs to the exact configured Supabase project host and expected bucket/path; reject HTTP and arbitrary external hosts unless explicitly approved by product policy.
5. Apply self-profile authorization to teacher photo updates and ensure session/teacher school/role parity.
6. Align deployed Edge source with the reviewed repository source only through a reviewed PR, CI Green, and explicit deployment approval. Preserve body-size and image-signature checks, and make student/admission cache policy private/no-store.
7. Add disposable tests for direct anonymous object GET/list denial, teacher/parent signed-URL authorization, cross-school IDs, first-login-required teacher sessions, path traversal/encoded traversal, host spoofing, stale photo URLs, and signed-URL expiry.

**Disposition:** Storage/media remains **in progress / not approved**. Source-level photo authorization contains useful tenant/path checks, but teacher first-login enforcement is missing, public setters accept noncanonical URLs, and the live public bucket configuration defeats per-record authorization for direct reads. No photos were accessed and no production Storage/Edge/RPC change was made.


### Shared utilities — Student QR and Telegram link lifecycle (partial)

**Student QR:** `rpc_get_or_create_student_qr` and `rpc_regenerate_student_qr` are SECURITY DEFINER and executable by anon/authenticated/service_role. Both omit `must_change_password`. They validate teacher session/school/role and use `students.view` or `students.edit` through the shared student helper; both operate only on active same-school students. Tokens are 20 random bytes. Responses include names, class/grade, gender, DOB, photo URL, house/home color, and the QR bearer token. Minimize this response to the fields actually needed for the QR card; do not log/persist raw tokens unnecessarily. Regeneration invalidates the previous token but emits no audit event. First-login teachers can obtain or rotate QR credentials if they have the relevant student permission.

**Telegram link:** `rpc_telegram_connect_start`, `rpc_telegram_connect_finish`, and `rpc_telegram_disconnect` are SECURITY DEFINER, service_role/postgres EXECUTE only, and omit `must_change_password`. Start checks only an unexpired web-session row, creates a 16-byte random connect token, and stores status `pending_connect`. Finish checks that the web session exists, reads Telegram ID/status by connect token, prevents a Telegram ID already linked to another teacher, then updates the teacher. It does not require `pending_connect`, check token age/expiry, consume the token, bind it to the initiating teacher/school, or verify the teacher is still active and the session role/school still match. Disconnect checks only session-token expiry before clearing the teacher's Telegram ID; it has no audit event.

The inspected `app_sessions` table has token, Telegram ID, teacher ID/name, school ID, status, device metadata, and created/linked/last-seen timestamps, but no expiry column. The active Supabase Edge Function inventory has no Telegram-specific Edge Function; the external trusted bot/backend caller remains unverified. Do not change these service-role-only RPCs until that caller is traced.

**Required remediation:** Bind each pending connect token to the initiating teacher, school, and session; enforce short expiry, exact pending status, and atomic one-time consumption; revalidate active teacher/school and role parity at finish; audit connect/disconnect and QR regeneration. Apply first-login policy to the service-side operation. This is a partial review of the 31-function shared-utilities bucket; other candidates remain open. No QR tokens, Telegram IDs, app-session rows, or student records were read; no production mutation or RPC execution occurred.


### Shared utilities — Parent communications, portal events, and student lookup (partial)

The eight inspected RPCs below are all SECURITY DEFINER, grant anon/authenticated/service_role EXECUTE, and omit `must_change_password`: `rpc_get_parent_comms`, `rpc_send_parent_comm`, `rpc_delete_parent_comm`, `rpc_parent_portal_event_create`, `rpc_parent_portal_event_delete`, `rpc_get_student_by_id`, `rpc_get_student_history`, and `rpc_get_student_parent_link_status`.

**Positive controls:** Parent communication reads are filtered by session school and class-scoped `communication.view`; send/delete use `communication.send/manage` and school-scoped rows. Student lookup/history use `students.view` via the student permission helper and constrain data/audit rows to the session school; history is capped at 100 entries. Parent-link status requires exactly one auth mechanism (web session or linked Telegram app session), validates active school/teacher, and for Telegram teacher roles checks active class assignment before returning parent Telegram ID/name.

**High-priority class-scope bypass:** `rpc_parent_portal_event_create` accepts both `p_student_id` and caller-supplied `p_class`. It resolves the student within the actor's school, but when `p_class` is nonblank it keeps that supplied class rather than requiring it to equal the student's actual class. It then checks `communication.send` against the supplied class and inserts an event containing the student ID plus that class. A teacher authorized for class B may therefore create a student-specific event for a same-school student in class A while the permission check is evaluated against B. Derive the class from the resolved student or reject a mismatch before permission evaluation. Add a synthetic cross-class regression test. Do not treat this as merely a first-login issue.

**Other findings:** `rpc_send_parent_comm` correctly checks communication permission against the resolved student's actual class when a student ID is supplied, but stores caller-supplied `p_name_en` and `p_class`; derive these fields from the canonical student row to prevent misattributed queued communications. Student-specific portal events should also validate event date ordering, event type, and title/description bounds. `rpc_get_student_by_id` returns DOB, gender, and photo URL in addition to identity/class fields; minimize output to caller need. `rpc_get_student_parent_link_status` returns parent Telegram ID and name, so keep it tightly permission-scoped and avoid logging its result. The history RPC returns audit metadata for all school audit actions containing that student ID; retain the limit and verify class-scope filtering is adequate for the intended staff roles.

**First-login disposition:** All eight omit the flag. Web teacher calls are therefore not blocked by first-login because the shared student/permission helper does not check it. The Telegram app-session branch of parent-link status is also not a web first-login flow; preserve its separate linked-session and class-assignment checks.

This is another partial pass through the 31-function Other/shared-utilities bucket. Frontend/AI caller parity and disposable runtime tests remain open. No student/parent rows, Telegram IDs, or audit records were queried; no production RPC was executed and no production changes were made.


### Shared utilities — Timetable and Homework RPC review (partial)

Eight additional live RPCs were inspected: `rpc_get_timetable`, `rpc_save_timetable`, `rpc_update_timetable`, `rpc_delete_timetable`, `rpc_get_homework`, `rpc_save_homework`, `rpc_update_homework`, and `rpc_delete_homework`. All are SECURITY DEFINER, grant anon/authenticated/service_role EXECUTE, and omit `must_change_password`.

**Timetable controls:** Reads filter rows by session school and apply `timetable.view` per class. Create checks `timetable.edit` for the supplied class and derives school/teacher from the session. Update checks permission on the old class and, when changed, on the new class; delete checks the existing row's class before a school-scoped delete. First-login is not enforced. Create/update do not visibly validate day/period/time bounds, subject validity, room length, or schedule conflicts; none of the four inspected definitions emits an audit event. Add server-side timetable invariants and conflict/concurrency tests.

**Homework controls:** Read filters by session school and applies `homework.view` with class/subject scope. Create checks `homework.create`; update checks both old and new class/subject scope; delete checks the stored class/subject before a school-scoped delete. Create/update/delete emit actor-attributed audit events. First-login is not enforced.

**Homework hardening:** `rpc_get_homework` clamps the lookback lower bound but has no visible upper cap, unlike other recent-list RPCs; cap it to a bounded maximum. Create/update resolve subject ID from active same-school subjects but do not explicitly reject a missing subject match before calling the permission helper; require a valid active same-school subject if that is the intended contract. Validate assignment/due-date ordering and text/page-field bounds. Preserve the old/new class+subject permission checks on update.

This is a partial pass through the 31-function Other/shared-utilities bucket. Caller reconciliation, table constraint review, and disposable runtime tests remain pending. No production data was queried and no production RPC was executed or changed.


### Shared utilities — Personal data, UI preferences, and school configuration (partial)

The inspected definitions include two service-role-only `rpc_get_my_data` overloads and five public anon/authenticated setters: `rpc_set_my_ui_prefs`, `rpc_set_school_branding`, `rpc_set_school_cover`, `rpc_set_school_logo`, and `rpc_update_school_config_web`. All are SECURITY DEFINER and omit `must_change_password`.

**`rpc_get_my_data` overloads:** Both are service_role/postgres EXECUTE only. The two-argument overload supports only the students table and filters rows by school plus `students.view` class permission. The three-argument overload contains an explicit deny-list for attendance, homework, daily reports, incidents, parent communications, timetable, subjects, and terms; the later branches for those same tables are therefore unreachable. Its students branch requires global `students.view` and returns all active students in the session school without class-level filtering. Treat this as a privileged bulk-read interface: trace every service-role caller and verify that only a trusted caller with the intended global student scope invokes it. The optional lookback has no visible upper bound.

**UI preferences:** `rpc_set_my_ui_prefs` updates only the current teacher's `ui_prefs` and allowlists sidebar module keys. This is a narrow self-profile mutation, but its session lookup does not enforce school/role parity and it omits first-login. Keep its accepted JSON keys strictly allowlisted and ensure it cannot become a general teacher-profile patch.

**School configuration:** `rpc_set_school_branding` and `rpc_update_school_config_web` validate session/teacher school and role parity and restrict callers to admin/super_admin. The general config RPC allowlists classes, grades, subjects, logo, and cover keys. However, it does not validate the shape, cardinality, or values of the supplied JSON arrays/objects, and neither setter validates the URL host/path for branding images. Add schema-level validation and use only the intended school-assets path.
 
**Legacy logo/cover setters:** `rpc_set_school_logo` and `rpc_set_school_cover` check an unexpired session and active teacher, then authorize based on `s.role` alone. They do not verify `t.school_id=s.school_id` or `t.role=s.role`, unlike the stronger branding/config RPCs. A stale session retaining admin role after a teacher role downgrade or school reassignment could therefore still pass this legacy role check if its session row remains valid. Require exact teacher/session school and role parity, active school, and first-login=false before allowing these admin mutations. They also accept arbitrary URLs and do not emit audit events.
 
**First-login disposition:** All seven reviewed signatures omit `must_change_password`. The two bulk-read functions are service-role-only and require caller tracing; the five setters are publicly executable and rely on their in-function session/role checks. The logo/cover setters have the most significant actor/session parity gap.

No teacher profile, school config, or student data rows were read or changed. This remains a partial review of the 31-function Other/shared-utilities bucket; caller reconciliation and disposable runtime tests are pending.


### Shared utilities — Leave approvals, monthly summary, and student checkouts (partial)

Four additional functions were inspected: `rpc_get_leave_requests`, `rpc_decide_leave_request`, `rpc_get_monthly_summary`, and `rpc_get_student_checkouts`. All are SECURITY DEFINER, anon/authenticated/service_role executable, and omit `must_change_password`.

**High-priority authorization gap — monthly summary:** `rpc_get_monthly_summary` validates only an unexpired session and active teacher joined by teacher ID. It does not verify session/teacher school and role parity, active school, or any permission key/class scope. It returns every `monthly_summary` row for the session school. Table metadata shows that each row can contain student ID/name, class, attendance totals/percentage, leave/absence days, reports sent, homework assigned, incident count, overall grade, and notes. Any active teacher session with the RPC token can therefore read all monthly summaries across classes in that school, including students outside their normal class scope. Add explicit session parity, active-school validation, and a scoped permission check before returning any rows; class-filter results for non-global roles. This is a confirmed source-level permission bypass, separate from the first-login gap.

**Leave requests:** `rpc_get_leave_requests` scopes to session school and applies `leave.view` per class for non-admin roles; admin/super_admin can view the school-wide set. It joins student names within the same school. First-login is not enforced.

**Leave decision integrity:** `rpc_decide_leave_request` validates decision values, same-school request, and class-scoped `leave.approve`, and writes an audit event. However, it reads the request status before the update without locking, then updates by ID/school without a conditional `status='Pending'` predicate. Concurrent approve/reject requests can race and both proceed from a stale Pending read. It also updates the request to Approved before checking that the same-school student exists; on a missing student it returns a JSON error normally, so the earlier status update may still commit without attendance marks. Approval loops over every date in the request range without a maximum duration check and upserts attendance as Leave, potentially replacing an existing attendance status. Lock the request row and perform an atomic conditional Pending-to-decision transition; resolve/validate the student and date range before state mutation; cap the number of days; define explicit precedence when leave overlaps existing attendance; and test concurrent decisions plus rollback behavior.

**Student checkouts:** `rpc_get_student_checkouts` uses `students.view` via the student permission helper and filters checkout rows by session school and student ID. It returns book title and checkout/due/return dates. Keep the school relationship explicit in the book join (`b.school_id=c.school_id`) as defense in depth. First-login is not enforced through the shared helper.

This remains a partial pass through the 31-function Other/shared-utilities bucket. No monthly summary, leave request, checkout, student, or audit rows were read; only function definitions and table column metadata were inspected. No production RPC was executed or changed.


### Shared utilities — Teacher access, signup, school approval, and legacy parent/chat RPCs (partial)

Six additional definitions were inspected: `rpc_send_chat_message`, `rpc_update_student_parent`, `rpc_link_admission_invoice`, `rpc_manage_teacher_access`, `rpc_approve_school`, and `rpc_email_signup`. All are SECURITY DEFINER. Five are anon/authenticated/service_role executable; `rpc_approve_school` is restricted to postgres/service_role. Only signup references `must_change_password` (it explicitly initializes the new account with the flag false).

**Teacher access management:** `rpc_manage_teacher_access` validates active teacher and exact session/teacher school+role parity and requires admin/super_admin. It applies granular permissions for catalog, list, teacher assignments, and permission changes; target teachers are constrained to the actor's school; super_admin targets are protected from ordinary admins; mutations write audit events. However, it does not check the acting admin's own `must_change_password`. Also validate that class names used in class/subject assignments exist in the current school, and ensure the target teacher remains active where assignment policy requires it. First-login admin can currently manage other teachers' access.

**School approval:** `rpc_approve_school(p_school_id)` has no caller identity/session/role parameter and performs no internal authorization; it activates the school and creates/updates its Admin teacher using the pending admin fields. EXECUTE is service_role/postgres only, so the immediate boundary is service-role credential protection. Trace all callers and ensure this is invoked only after a separately authenticated platform-owner approval. The returned row includes admin Telegram/contact identifiers and should remain inside the trusted service boundary. Add an immutable actor/reason audit event and idempotency/concurrency tests.

**Email signup:** Public signup validates basic email shape, a six-character minimum password, nonblank name, and one-time unredeemed invite under row lock. Invite redemption creates an active teacher and consumes the invite atomically; new-school signup creates an active school/admin. Both initialize `must_change_password=false` and immediately issue a session. Review password policy against the production auth standard (six characters is weak), add rate limiting/abuse controls outside the RPC, normalize/validate email robustly, and validate invite role/school status at redemption. The first-login flag being false is intentional for self-selected credentials but should not be confused with admin-reset credentials, which must require password change.

**Legacy parent/chat and admission-invoice functions:** The inspected `rpc_send_chat_message`, `rpc_update_student_parent`, and `rpc_link_admission_invoice` are publicly executable SECURITY DEFINER functions and omit `must_change_password`. Their exact argument-level authorization and tenant invariants need separate caller-by-caller review before relying on them. Do not assume the newer session-bound Chat RPC controls apply to legacy `rpc_send_chat_message`; its caller-supplied school/teacher/name arguments were previously identified as a separate ACL/caller audit item. Parent-contact updates and admission-invoice linking are sensitive cross-domain mutations and require same-school student/admission/invoice joins plus actor permission checks. No mutation was executed in this review.

This is a partial continuation of the 31-function Other/shared-utilities set, not a complete closure. Frontend/Edge caller tracing and disposable runtime tests remain pending. No school, teacher, student, parent, invoice, or chat rows were queried or changed.


### Attendance RPC review — live overloads and legacy service-role paths

Three attendance RPC names were inspected, including **three overloads** of `rpc_save_attendance`. All definitions are SECURITY DEFINER and omit `must_change_password`.

**Current web read/save paths:**
- `rpc_get_attendance(p_session_token,p_days_back)` validates unexpired session and exact teacher/session school+role parity, filters to session school, caps lookback to 365 days, and applies `attendance.view` per class for non-admin roles. Admin/super_admin receive school-wide rows. It does not verify active school status and does not enforce first-login.
- `rpc_get_attendance_audit` validates active school, active teacher and exact session parity, requires admin/super_admin plus `attendance.audit.view`, bounds output to 100, validates date ordering, and filters audit rows by session school. It still omits first-login.
- Web `rpc_save_attendance(p_session_token,p_class,p_date,p_records)` validates session parity, `attendance.edit` on the requested class, date/array shape, duplicate student IDs, status allowlist, note length, and that every student is active and in the same school/class before deleting/replacing that class/date set. It writes an audit event. This prevalidation reduces partial-write risk, but concurrent saves for the same class/date can still race; add transaction/concurrency tests and consider a class/date advisory lock or equivalent serialization. It omits first-login through the shared permission helper.

**Legacy service-role overloads — privileged boundary:**
- `rpc_save_attendance(p_school_id,p_teacher_id,p_class,p_date,p_records)` and `rpc_save_attendance(p_school_id,p_class,p_date,p_teacher_tg,p_records)` are EXECUTE restricted to postgres/service_role. They accept caller-supplied school/teacher/class identifiers, do not validate the teacher's active status or school membership, and replace attendance rows for the supplied school/class/date before inserting records. They do not validate that each student belongs to that school/class or that statuses are in the allowed set. These are not directly callable by anon/authenticated under the inspected ACL, but they are high-impact service-role entry points: trace each trusted caller, validate caller-derived tenant identity and student membership, and ensure untrusted request parameters cannot flow into these arguments.
- Because the overloads delete existing rows before iterating/inserting, malformed records or downstream constraint failures need explicit rollback tests. Keep the whole operation atomic and validate the full payload before deletion.

**Disposition:** The current web path has meaningful school/class validation, but first-login is missing. Legacy service-role overloads require caller tracing and stricter tenant/student validation before they can be considered safe. No attendance rows were queried or changed; no RPC was executed.


### Academics RPC review — Subjects, terms, assessments, grades, and report cards

Ten live definitions were inspected: `rpc_add_subject`, `rpc_get_subjects`, `rpc_add_term`, `rpc_get_terms`, `rpc_create_assessment`, `rpc_delete_assessment`, `rpc_get_assessments`, `rpc_get_grades`, `rpc_get_report_card`, and `rpc_save_grades`. All are SECURITY DEFINER and omit `must_change_password`.

**Catalog and term controls:** Subject/term list RPCs validate active teacher, session school/role parity, active school, and `academics.catalog.view`; rows are filtered by session school. Subject/term create RPCs validate active teacher and exact school/role parity and restrict to admin/super_admin, but omit active-school validation, granular catalog-edit permission, first-login, and audit events. Subject creation checks duplicate active names but has no visible length/format bounds or concurrency-safe unique enforcement. Term creation clears the current term before inserting a new one; validate academic year/order/date ordering and enforce at most one current term with a database constraint or transaction-safe invariant. Add actor-attributed audit events.

**Assessment controls:** Create validates session parity, class/subject scoped `assessment.create`, title/class/subject presence, positive max score, weight 0–100, time ordering, same-school term/active subject, and existence of active students in the class; it writes an audit event. Delete resolves the assessment within session school, checks `assessment.delete` for its class+subject, deletes only within school, and audits. Read scopes by school and class/subject/term filters and applies `assessment.view`. All three omit first-login. Add title/type bounds and ensure optional filters cannot accidentally broaden results beyond intended permission scope.

**Grade controls:** Grade read resolves the assessment within the actor's school, checks `assessment.view` for its class+subject, then returns grades filtered by session school and assessment ID. Grade save resolves same-school assessment, checks `assessment.edit`, rejects empty/non-array/duplicate payloads, requires every student to be active and in the assessment class/school, validates numeric score range and comment length, upserts grades, and writes an audit event. These are positive controls, but first-login is still absent through the shared helper. Add row-lock/idempotency tests for concurrent grade submissions and verify the grade upsert conflict key is tenant-safe.

**Report card join integrity:** `rpc_get_report_card` checks the requested class permission and verifies that the term belongs to the actor's school. It filters students by school/class/active status. However, the aggregation joins `grades` to `students` by student ID only, `assessments` to grades by assessment ID only, and `subjects` to assessments by subject ID only; it does not explicitly carry school_id through these joins. Even if current IDs are globally unique, add matching school predicates at every join as tenant-isolation defense in depth. The function also omits active-school validation and first-login.

**Disposition:** The inspected academic paths generally bind reads/writes to the session school and class/subject permission checks. The most important hardening items are first-login enforcement, explicit tenant predicates in report-card joins, term/current-term invariants, and audit coverage for catalog changes. No student grades, assessment rows, or report-card data were read; no RPC was executed or changed.


### AI execution / confirmation RPC review — live security boundary

Six AI execution/confirmation RPC definitions were inspected, including both overloads of `rpc_ai_execution_authorize`. All are SECURITY DEFINER and anon/authenticated/service_role executable.

**Positive controls in authorize:**
- Both authorize overloads validate active teacher and exact session/teacher school+role parity, and explicitly require `must_change_password=false`.
- The preflight overload resolves action/RPC only from the active canonical `private.ai_action_execution_registry`, checks permission-key and scope-type parity against `permission_definitions`, validates scope input shape, checks current permission, denies multi-action classifications, and rejects a boolean-only confirmation claim.
- The confirmed overload requires a 64-hex action digest, deterministic execution-idempotency binding, a confirmation row locked `FOR UPDATE`, matching session/teacher/school/action/RPC/risk/digest/scope, prior consumption, non-cancelled/non-expired state, and rechecks current permission before atomically claiming execution authorization. This provides meaningful replay and race controls at the authorization boundary.

**First-login gaps in adjacent RPCs:**
- `rpc_ai_confirmation_create`, `rpc_ai_confirmation_consume`, and `rpc_ai_confirmation_cancel` do not check `must_change_password`. They can create, retrieve/consume, or cancel confirmation records while the teacher still requires first-login password change.
- `rpc_ai_execution_reserve` and `rpc_ai_execution_complete` also omit the flag. They validate session parity and bind records to session/teacher/school, but reserve does not independently require a prior successful authorization proof; complete can mark a reserved record completed/failed and persist caller-supplied result JSON.
- The two authorize overloads are correctly first-login-gated, but the entire AI lifecycle should use one consistent server-side first-login contract so a gated teacher cannot manipulate confirmation/idempotency state through adjacent RPCs.

**Confirmation payload trust boundary — high priority:**
- `rpc_ai_confirmation_create` accepts caller-supplied `action`, `resolved_rpc`, `resolved_args`, `risk_class`, and `action_digest`. It only syntax-checks the RPC name and limits expiry to five minutes; it does not itself prove that the action/RPC pair is in the canonical registry or that resolved args are the server-resolved canonical args.
- The confirmed authorize overload checks the registry action/RPC and validates a special `__scms_execution_scope` object in `resolved_args`, but the inspected body does not prove that the remaining resolved RPC arguments match that scope marker or a canonical server-generated argument schema. If downstream dispatch trusts these stored arguments, an attacker may attempt to bind a permitted class/subject scope marker to different target IDs/arguments. This is a **potential authorization-to-payload binding gap** requiring immediate end-to-end trace of the caller that constructs confirmation payloads and the dispatcher that executes them. Do not label it an exploitable bypass until that dispatch path is verified.
- Require confirmation creation to derive action/RPC/risk/scope/args server-side from a canonical resolver, or validate every argument against an action-specific schema and recompute the digest server-side. At dispatch, execute only the immutable canonical argument payload that was included in the digest and authorized.

**Other hardening:**
- Bound `resolved_args` and `p_result` JSON size/depth; reject unknown keys and secret-bearing fields.
- Require reserve to reference a valid, successfully authorized confirmation/execution claim, rather than allowing an independent idempotency reservation based only on caller-provided action/RPC/digest.
- Ensure complete can transition only a matching reserved record with the same execution authorization and immutable action binding; enforce result-size limits and prevent caller-controlled audit payload injection.
- Add concurrent consume/authorize/reserve/complete replay tests and verify audit correlation across confirmation, authorization, dispatch, and completion.

**Disposition:** The confirmed authorization RPC has strong session, permission, confirmation, scope-marker, and replay controls, but adjacent lifecycle RPCs omit first-login. The confirmation payload-to-dispatch argument binding needs end-to-end proof before AI execution can be considered production-safe. No AI action was executed and no idempotency/confirmation rows were read or changed.


### Authentication / first-login lifecycle — live login, bootstrap, verify, logout, and password change

Nine auth RPC definitions were inspected. All are SECURITY DEFINER. Login and password-change RPCs return or inspect the first-login flag; bootstrap does not.

**Confirmed first-login gate failure at bootstrap/session lifecycle:**
- `rpc_web_session_verify` correctly validates active teacher and session/teacher school+role parity and returns `must_change_password`. However, it renews the session for 30 days even when the flag is true.
- `rpc_web_bootstrap` validates active teacher and exact school/role parity but does not select/check/return `must_change_password`; it returns school configuration, class lists, assignments, and effective permissions and renews the session for 30 days. A caller can therefore reach the full bootstrap payload without completing first-login password change.
- The shared permission helpers and many business RPCs also omit the flag, as recorded in the earlier domain reviews. The required control must be enforced server-side across all teacher web-session business RPCs, not just in the UI or bootstrap.

**Password change:**
- `rpc_change_password` validates session expiry, active teacher, and exact session/teacher school+role parity. It intentionally skips old-password verification only when `must_change_password=true`, then updates the password hash, clears the flag, and sets `password_changed_at`.
- The inspected body has no visible new-password length/complexity check and does not explicitly reject null/blank input before hashing. Confirm the behavior of `_scms_hash_password` and enforce the password policy inside the trusted server boundary.
- It does not revoke other active web sessions after password change. Define whether password change/reset must invalidate all other sessions, rotate the current session, and/or require reauthentication; test concurrent session use during the transition.
- The function returns success but does not emit an actor-attributed password-change audit event. Record the event without storing credentials or hashes.

**Login paths:**
- Email/password and teacher login/login-name variants verify password hash, active teacher status, and create random 32-byte session tokens. They return the first-login flag so the frontend can branch, but server-side business access is not gated consistently.
- Email login looks up the first matching email and does not explicitly check active school status or enforce a unique normalized email invariant in the function. Login-name login similarly depends on uniqueness of normalized login_name; verify database uniqueness and avoid ambiguous account resolution.
- Google login is service_role/postgres EXECUTE only and trusts the service caller to supply verified Google claims. It returns first-login state for linked users; new invite/school registrations set the flag false. Its invite lookup does not use `FOR UPDATE`, unlike email signup, so concurrent redemptions need a unique/atomic consume guarantee and race tests. Trace the trusted caller and prove it validates Google issuer, audience, signature, nonce, email verification, and subject/email binding before calling this RPC.
- Teacher-card login uses a hashed, expiring, one-time challenge and `FOR UPDATE`, then checks the teacher's active status and password before creating the session. It returns first-login state. Preserve the challenge one-time/expiry controls.

**Logout:**
- `rpc_web_logout` deletes only the supplied session token and returns success even if it did not exist. This is a suitably narrow first-login-safe action; consider audit/telemetry for logout and ensure clients clear local session material regardless of response.

**Required gate design:** Permit only session verification (without extending a first-login session), password change, and logout while `must_change_password=true). Password change should clear the flag only after policy validation and successful hash update. All other web teacher business RPCs, bootstrap data, photo authorization, QR, Chat, and AI lifecycle calls must fail closed until the flag is false. Preserve parent/app-session flows that use different authentication principals.

No password, login credential, session token, or teacher row was read; only live function definitions/ACLs were inspected. No login, password change, or logout RPC was executed.


### Daily Reports RPC review — student wellbeing notes and report mutation

Four live RPCs were inspected: `rpc_get_daily_reports`, `rpc_save_daily_report`, `rpc_update_daily_report`, and `rpc_delete_daily_report`. All are SECURITY DEFINER, anon/authenticated/service_role executable, and omit `must_change_password`.

**Positive controls:** Save/update/delete validate active teacher session and exact session/teacher school+role parity; resolve the report/student within session school; apply `daily_report.edit` or `daily_report.delete` for the canonical class; and write actor-attributed audit events. Read filters by session school, caps lookback at 365 days, and applies `daily_report.view` per class. Mutations use the actor teacher ID and school from the session rather than caller-supplied tenant identifiers.

**Findings:**
- `rpc_save_daily_report` accepts caller-supplied `p_name_en` and writes it into the report rather than deriving the canonical name from the resolved student row. A permitted teacher can therefore create a misleading/misattributed student daily report. Use `v_student.name_en` from the same-school student row.
- `rpc_get_daily_reports` session lookup checks active teacher and same school but does not require `t.role=s.role` in that initial lookup or validate active school. The downstream permission helper checks exact role parity for each row, which currently limits exposure, but make the session lookup consistent and fail closed before query execution.
- Daily report save/update accept meal, mood, nap duration, toilet flag, and behaviour note without visible allowlists/range/length constraints. Add bounded nap minutes, known mood/meal values (or explicit documented free-text policy), and note length controls. This is sensitive child wellbeing information.
- Save performs delete-then-insert for a student/date and update/delete are scoped by report ID plus school. Preserve the class permission check and audit event; add concurrency tests for simultaneous save/update/delete on the same student/date and consider a unique constraint on school/student/date if only one report per day is intended.
- All four functions rely on the shared permission helper for class authorization and therefore remain accessible to a first-login-required teacher who has the relevant permission.

**Disposition:** School/class checks are present for the main mutation paths, but first-login is absent, student display name is caller-controlled, and child wellbeing fields need stronger validation. No daily report rows or student data were read or changed; no RPC was executed.


### Incident RPC review — sensitive student safety records

Four live RPCs were inspected: `rpc_get_incidents`, `rpc_save_incident`, `rpc_update_incident`, and `rpc_delete_incident`. All are SECURITY DEFINER, anon/authenticated/service_role executable, and omit `must_change_password`.

**Positive controls:** All resolve data by session school and apply `incident.view/create/edit/delete` through the shared class permission helper. Create resolves the student in the session school and derives the stored class from the student row. Update/delete resolve the incident by ID plus session school and check permission against the stored class. Read caps lookback to 365 days and filters rows by school/class permission.

**Findings:**
- Incident session lookups join active teacher and same school but do not directly require `t.role=s.role`; the downstream permission helper enforces exact parity for class authorization. Make the initial session validation consistent and reject stale role sessions before any row lookup.
- `rpc_save_incident` stores caller-supplied `p_name_en` instead of the canonical student name. Derive it from the resolved same-school student row to prevent misattribution.
- Type/severity values, description/action text lengths, and date bounds have no visible allowlist/size validation. Add explicit incident-type and severity enums, bounded text, and a date policy.
- Save/update/delete do not emit actor-attributed audit events in the inspected definitions. Incident records are safety-sensitive; add create/update/delete audit events with actor, school, incident ID, and changed-field metadata while avoiding unnecessary copies of sensitive narrative text.
- Update returns the entire incident row, including sensitive description/action fields. Confirm that every caller needs the full record and minimize the response.
- The `parent_notified` boolean is caller-controlled and is not evidence that a Telegram/email notification was actually delivered. Treat it as a manually asserted status only, or derive it from a notification-delivery event/outbox.

**Disposition:** Tenant/class permission checks exist, but first-login is absent, some identity fields are caller-controlled, and audit/validation controls are insufficient for sensitive incident records. No incident rows or student data were read or changed; no RPC was executed.


### Library RPC review — books, checkouts, and inventory consistency

Seven live Library RPCs were inspected: `rpc_add_book`, `rpc_update_book`, `rpc_delete_book`, `rpc_get_books`, `rpc_get_book_checkouts`, `rpc_checkout_book`, and `rpc_return_book`. All are SECURITY DEFINER, grant anon/authenticated/service_role EXECUTE, and omit `must_change_password`. Session lookups in these functions generally verify an unexpired session and active teacher but do not themselves enforce teacher/session school+role parity; the shared `web_has_permission` helper does enforce parity and permission before protected work.

**Positive controls:** Book list is filtered by session school; checkout creation locks the same-school book row `FOR UPDATE`, checks `library.manage`, verifies the student belongs to the session school, and decrements available copies; return updates only an unreturned checkout in session school and increments the book count; delete refuses when active checkouts exist; mutations use session-derived school/teacher IDs.

**Inventory and tenant hardening:**
- `rpc_update_book` counts active checkouts by `book_id` without `school_id`; `rpc_delete_book` does the same. Add explicit school predicates to every checkout count, even if current book IDs are globally generated.
- `rpc_return_book` increments `library_books.available_copies` by book ID only. Add `school_id=v_sess.school_id` and verify exactly one book row was updated; otherwise fail/rollback rather than report a successful return with inconsistent inventory.
- `rpc_get_book_checkouts` joins students by `student_id` only. Add `st.school_id=c.school_id`; the checkout row is school-filtered, but the join should independently enforce tenant parity.
- `rpc_get_books` aggregates active checkout counts by book ID globally. Scope the aggregation to the current school or join it to same-school books.
- Checkout creation locks the book row, which is a good concurrency control for decrementing inventory. Return does not lock/return the corresponding book row and needs concurrent checkout/return tests to prove available count cannot drift. Add a reconciliation invariant: `available_copies = total_copies - active_checkout_count`, with explicit policy for inventory reductions below currently checked-out count.
- `rpc_update_book` accepts a lower total-copy count and clamps available copies to zero even if active checkouts exceed the new total; reject such reductions or preserve a clear overcommitted inventory state.
- Add title/author/ISBN/category/notes bounds, positive-copy policy (current add path silently clamps negative counts to zero), due-date validation, and audit events for add/update/delete/checkout/return.

**Table constraints observed:** `library_books` has school FK and nonnegative checks for total/available copies. `library_checkouts` has FKs to book, school, student, and creator, but no composite school-aware foreign keys were observed in the inspected constraint list. Treat application predicates as mandatory and consider composite unique/FK constraints to bind book/student/teacher to the same school.

**Disposition:** No first-login gate exists in any of the seven functions. No book, checkout, student, or inventory rows were read or changed; only function definitions, ACLs, and table constraint metadata were inspected.

### Transport RPC review — routes and student assignments

Eight live Transport RPCs were inspected: `rpc_add_route`, `rpc_update_route`, `rpc_delete_route`, `rpc_get_routes`, `rpc_get_route_detail`, `rpc_assign_student_transport`, `rpc_get_student_transport`, and `rpc_remove_student_transport`. All are SECURITY DEFINER, anon/authenticated/service_role executable, and omit `must_change_password`.

**Positive controls:** Route list/detail and route mutations use `transport.view/manage` via the shared permission helper; route mutations derive school from the session and constrain the target route by that school. Assignment/removal use `students.edit` through the student permission helper and validate the student/route against the session school. Route-detail returns only students assigned to the selected same-school route.

**Tenant and permission consistency findings:**
- `rpc_get_student_transport`, `rpc_remove_student_transport`, and `rpc_assign_student_transport` perform a second session lookup joined to teachers by teacher ID only, without explicit `t.school_id=s.school_id` or `t.role=s.role`. The preceding student permission helper enforces these checks, so this is not by itself a confirmed bypass; nevertheless, use one canonical session-validation pattern and reject stale/mismatched sessions consistently.
- `rpc_get_student_transport` joins route by route ID only. Add `r.school_id=stt.school_id` to prevent a cross-school route label/driver detail from ever being attached to a student's assignment.
- `rpc_get_routes` aggregates assignment counts by route ID without school predicate; scope the subquery by school and bind it to same-school routes.
- `rpc_get_route_detail` joins students by student ID only; add `st.school_id=stt.school_id` as defense in depth.
- `rpc_assign_student_transport` upserts on `student_id` and does not update `school_id` on conflict. Preserve the canonical school from the resolved student row and reject any conflict whose existing assignment belongs to another school. A composite uniqueness/FK design on (school_id, student_id) and (school_id, route_id) would make tenant binding structural.
- The route table constraints show only a school FK and primary key; student_transport has FKs on route_id, school_id, and student_id separately, but no composite school-aware FK was observed.
- Route detail returns student names, classes, and photo URLs plus pickup/dropoff details. Keep this endpoint limited to users with the intended school-wide transport permission and avoid logging the payload.
- Route add/update accept driver phone, vehicle info, and notes without visible length/format constraints. Add bounded fields and phone normalization; audit route and assignment mutations.
- Assignment accepts arbitrary pickup/dropoff times without validating their ordering or relation to school policy. Validate time windows and ensure route is active if routes have an active-state concept.

**Disposition:** The main route/assignment operations have school-level checks, but explicit school predicates are missing from several joins/aggregations and first-login is absent throughout. No route, assignment, student, driver, or contact data rows were read or changed; only function definitions, ACLs, and table constraint metadata were inspected.


### Storage / media authorization review — student, admission, teacher photos

Seven photo-related RPCs were inspected: service-role-only `rpc_authorize_student_photo_read`, `rpc_authorize_student_photo_upload`, `rpc_authorize_admission_photo_read`, `rpc_authorize_admission_photo_upload`; and public anon/authenticated/service_role `rpc_set_student_photo`, `rpc_set_admission_photo`, `rpc_set_teacher_photo`. All are SECURITY DEFINER and omit `must_change_password`.

**Positive controls:**
- Student photo read supports either a matching, unexpired parent session for the exact student or a teacher web session with active teacher/school/role parity, active school, same-school active student, and class-scoped `students.view`.
- Student upload authorization requires active teacher/session/school parity and class-scoped `students.edit`.
- Admission photo read/upload authorization is service_role/postgres-only; each validates teacher session parity, active school, same-school admission, and `admissions.view/manage`. Read additionally validates the stored object path against the school/admission prefix and filename pattern.
- Student photo setter validates the teacher session/school/role, active school, `students.edit`, and a URL in the student-photos bucket under the exact school/student prefix.

**Critical privacy boundary — public Storage bucket:**
- Live bucket metadata shows `student-photos` is **public**, with 3 MiB size limit and JPEG/PNG/WebP MIME allowlist. Live `storage.objects` policies include a PERMISSIVE public SELECT policy whose predicate is only `bucket_id='student-photos'`. Therefore the read-authorization RPC is not an access-control barrier for direct object URLs: anyone who obtains a photo URL can read the object without a parent/teacher session. This affects student photos and admission applicant photos stored in the same bucket. Treat as a confirmed public-read exposure by configuration, not as proof that an attacker enumerated any objects. No photos or object rows were accessed.
- `school-assets` is also public with a public SELECT policy; this may be intentional for public website branding, but confirm that no student/parent-sensitive media is ever placed there.
- The two inspected buckets have 3 MiB / 5 MiB limits respectively and JPEG/PNG/WebP allowlists. No write policy for anon/authenticated was returned by the inspected `storage.objects` policy inventory; upload appears to depend on trusted service-role handling, which still needs caller tracing.

**Setter and URL integrity findings:**
- `rpc_set_admission_photo` accepts any caller-supplied `p_photo_url` and writes it after only same-school admission authorization. It does not enforce the student-photos bucket, school/admission prefix, filename format, or MIME/content validation. This can attach an arbitrary external URL or another object's URL to an admission record. Reuse the strict admission path contract and validate upload completion metadata server-side.
- `rpc_set_teacher_photo` is self-only by session teacher ID/school, but does not call a permission helper, does not verify session role parity, does not enforce first-login=false, and accepts an arbitrary URL. If self-profile photo changes are intended, constrain to an approved bucket/path and validate content type/size; otherwise require the canonical profile-edit permission.
- `rpc_set_student_photo` returns student identity/name/class/status/photo fields, but no parent/health fields; keep this narrow response.
- Read authorization functions return object paths, not signed URLs. With the current public bucket this does not restrict direct reads. For private storage, issue short-lived signed URLs only after the relevant parent/teacher authorization, and ensure the browser never receives a service-role key.
- Student photo path checks reject traversal and enforce school/student prefix; read supports legacy paths but checks for path reuse by another student. Admission read validates school/admission prefix and filename. Keep these checks when migrating to private storage.

**Required remediation sequence:** (1) Trace every frontend/Edge/service-role upload and image-render caller; (2) design a private-bucket migration with compatibility and rollback plan; (3) change reads to authorization-gated short-lived signed URLs; (4) update photo setters to accept canonical object paths rather than arbitrary URLs; (5) add synthetic tests for cross-school paths, cross-student paths, expired parent sessions, stale teacher roles, unauthorized direct reads, and upload MIME/size spoofing. Do not flip the bucket to private until all consumers are proven compatible, because existing public URLs and website/parent rendering may break.

**First-login disposition:** All seven photo RPCs omit `must_change_password`. The four authorization RPCs are service_role-only, but their internal teacher web-session checks still need the first-login gate. Student/admission setters use permission helpers or school checks; teacher photo setter is a self-profile path with no first-login check.

No photo objects, photo URLs from records, student/parent/admission rows, or storage object rows were read. Only RPC definitions/ACLs, bucket metadata, and Storage policy definitions were inspected. No upload, download, bucket change, or production mutation occurred.


### Storage caller reconciliation — frontend and Edge Function source

The storage RPC review was reconciled against the current GitHub main frontend and Edge Function source.

**Verified frontend flows:**
- Student list reads call API.signStudentPhotoUrls, which sends up to 100 student IDs per request to student-photo-signed-urls; the Edge Function independently calls rpc_authorize_student_photo_read for each ID and issues a 300-second signed URL. On failure, the frontend clears photo URLs rather than falling back to the stored URL.
- Student photo upload uses upload-school-asset with kind=student; the Edge Function validates session/teacher/school parity, calls rpc_authorize_student_photo_upload, verifies image signature/MIME/size, and writes a UUID path under school_id/student_id/. The subsequent DB update uses rpc_set_student_photo.
- Admission list/detail reads call API.signAdmissionPhotoUrls, which calls admission-photo-signed-urls and clears the image on failure rather than falling back to the stored public URL. Admission upload uses upload-school-asset with kind=admission, calls rpc_authorize_admission_photo_upload, and writes under school_id/admissions/admission_id/; the UI then stores the returned URL through rpc_set_admission_photo.
- Teacher profile photos are intentionally uploaded to the public school-assets bucket using upload-school-asset(kind=teacher), then saved through rpc_set_teacher_photo. The branding UI describes this as self-service for the logged-in teacher.

**Important distinction:** The signed-URL frontend behavior is correctly fail-closed and short-lived, but the live student-photos bucket remains public. A stored public object URL can still be fetched directly outside these UI flows, so signing does not enforce confidentiality until the bucket and public SELECT policy are changed. Do not interpret the signed-URL flow as proof that current photos are private.

**Edge Function source controls and gaps:**
- Repository upload-school-asset validates a bounded multipart body, allowed kinds, file size, declared MIME and image signature; verifies an unexpired web session, active teacher, exact teacher/session school+role parity, active school; and delegates student/admission authorization to the dedicated RPCs. Service-role credentials remain server-side. This is a positive control.
- The upload handler has no explicit must_change_password=false check in its own session validation. Its student/admission authorization RPCs also omit the flag. Thus a first-login-required teacher can still upload photos if their underlying edit/manage permission passes.
- The student/admission signed-URL Edge Functions use server-side service-role calls to the corresponding authorization RPCs, bounded JSON input, per-ID authorization, 300-second signed URLs, and private/no-store response headers. The student signing flow also supports a valid parent session for the exact student. The teacher authorization RPCs do not enforce first-login.
- The repository upload handler returns a public URL and comments that bucket privacy is a separate rollout gate. The separate deployment-drift audit records that live upload-school-asset v6 still uses year-long public cache headers for student/admission objects, while current repository source uses private/no-store for these uploads. Treat deployed code, not GitHub main, as production truth until parity is proven.
- rpc_set_admission_photo is only called after the trusted upload flow in the inspected UI, but its own server-side contract still accepts arbitrary URL values. A caller bypassing the normal UI can store an external or wrong-object URL if it has admissions.manage.
- Teacher photo uploads use the public school-assets bucket by design; this is different from student/admission photos and should remain a separate explicit product/privacy policy.

**Caller-trace disposition:** The normal frontend upload/signing paths are identified in js/02C_api_students.js, js/02G_api_admissions.js, and js/26_branding.js. Runtime behavior and deployed frontend/Edge version parity remain unverified. No real photo, object path from a database row, or Storage object was accessed; no Edge Function was invoked.
