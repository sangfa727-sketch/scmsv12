# DCC Trusted Identity Architecture Decision

**Status:** Proposed — documentation only  
**Scope:** Developer Control Center (DCC) platform-operator authentication and trusted server boundary  
**Production effect:** None. No migration, secret, provider setting, endpoint, or action is changed by this decision record.

## 1. Decision summary

DCC must use a **dedicated Supabase Auth identity for platform operators**, separate from SCMS school-user login. DCC must not elevate, reinterpret, or accept a teacher/admin `app_web_sessions` token as a platform-operator identity.

The existing `dcc_private.operator_grants.auth_user_id` foreign key to `auth.users(id)` is consistent with this separation, but it does not provision an operator or prove that a request is authenticated.

All DCC requests must pass through a server-side Edge Function (or equivalent trusted server) that:

1. validates the Supabase access token against the configured Supabase Auth project;
2. requires an authenticated user and an MFA assurance level of **AAL2** for privileged DCC access;
3. loads the current operator grant from `dcc_private.operator_grants` using the verified Auth user UUID;
4. requires `status = 'active'` and checks current capabilities and scope;
5. loads action policy from the server-owned registry, never from request JSON;
6. resolves target resources and their authoritative tenant/school server-side;
7. validates the exact, independent approval record when required;
8. performs approval consumption, idempotency reservation, action execution, and audit writes in a transactionally safe design.

If any required verification or dependency is unavailable, the request is denied. No fallback to teacher session, client-provided role, browser state, or request-supplied operator record is permitted.

## 2. Evidence from the current repository

The current SCMS school-user authentication model is a custom session model:

- `rpc_teacher_login` and `rpc_teacher_login_by_login_name` create random tokens in `public.app_web_sessions` with `teacher_id`, `school_id`, and `role`.
- School-scoped RPC authorization re-joins the session to the current `public.teachers` record and checks current school, role, status, and expiry.
- `js/02B_api_auth.js` bootstraps using `rpc_web_bootstrap(p_session_token)`; it does not establish a Supabase Auth user identity.
- Some existing Edge Functions use the service-role key to look up `app_web_sessions` and then revalidate the current teacher and school records. This is a pattern to review, not permission to reuse teacher sessions for DCC.
- The DCC persistence migration defines `dcc_private.operator_grants.auth_user_id` as a foreign key to `auth.users(id)`. The current teacher login flow does not, by itself, establish a mapping from a teacher session to that Auth UUID.

Consequently, a school admin or `super_admin` role is not equivalent to a DCC platform operator. A teacher session must never satisfy DCC authentication.

## 3. Dedicated operator identity lifecycle

### Provisioning

- Disable public/self-service DCC operator enrollment.
- An operator must be invited/provisioned through a separately reviewed, trusted administrative procedure.
- The provisioned Supabase Auth user UUID must match exactly one `dcc_private.operator_grants.auth_user_id`.
- New grants remain `pending` until identity ownership, MFA enrollment, capability set, scope, and approver separation are reviewed.
- Activation must be an explicit audited operation by an authorized independent provisioner; no client can activate its own grant.
- No default platform-wide capabilities or implicit wildcard scopes.

### Authentication and MFA

- Authenticate with Supabase Auth dedicated operator credentials.
- Require a valid, non-expired access token verified by the trusted server against the configured Auth project. Do not decode JWT claims without cryptographic/provider verification.
- Require MFA AAL2 for DCC privileged routes. Enrollment alone is not enough; the request's current assurance level must satisfy the server-side AAL2 check.
- Enforce reauthentication/step-up for high-risk actions according to the action registry.
- Do not accept SCMS `app_web_sessions`, Telegram init data, teacher PIN, or browser localStorage as DCC operator credentials.
- On operator disable/revoke, deny new requests immediately by re-reading the current grant; revoke relevant Auth sessions as a defense-in-depth lifecycle operation.

### Authorization

- The verified Auth UUID is the actor key. Never accept actor ID, role, scope, capabilities, or approval state from request JSON.
- Load the active grant and current action policy on every request (or use a cache with a rigorously bounded invalidation model; default is no authorization cache).
- Resolve target school from the authoritative resource row, not from caller-provided `targetSchoolId`.
- For school-scoped operators, require target school membership in the grant. Platform scope must be an explicit grant, not an empty-array interpretation.
- Approver must be a different active Auth user with the specific `approve:<action>` capability and scope covering the same authoritative target.
- Bind approval to action, target type, target ID, target school, canonical intent digest, expiry, and one-time consumption.

## 4. Trusted Edge Function boundary

The proposed runtime is a dedicated DCC Edge Function, isolated from public school-user endpoints.

Required boundary controls:

- POST-only JSON API; strict content type, bounded body, schema validation, request size limits, and no-store responses.
- Restrictive CORS allowlist for the DCC origin(s); CORS is not authentication.
- Verify the bearer token with Supabase Auth using server-side verification. Then verify AAL2 using the Auth assurance-level API or equivalent verified server-side claims.
- Use service-role credentials only inside the Edge Function, never in the browser. Do not log authorization headers, raw tokens, secrets, approval payloads, or personal data.
- Read operator grant, action definition, target record, and approval from server-owned storage.
- Do not expose generic PostgREST access or arbitrary SQL/RPC execution to the client.
- Restrict the function's callable action IDs to a reviewed server-side allowlist. The existing action registry remains disabled until the full execution boundary passes its release gate.
- Return generic denial responses externally; retain bounded internal reason codes in the audit log.

## 5. Atomic execution and audit requirements

The pure `authorizeDeveloperAction` helper is a decision component, not an execution boundary. It cannot guarantee one-time approval consumption.

Before any action can be enabled, the trusted repository/execution layer must provide an atomic operation that:

1. locks and validates the active approval row;
2. verifies the actor, independent approver, action, target, authoritative school, intent digest, and expiry;
3. reserves the unique idempotency key bound to actor + action + intent;
4. consumes the approval exactly once;
5. records an append-only accepted/denied event;
6. performs only the server-owned action implementation;
7. records success/failure and a redacted result with a correlation ID.

Concurrent duplicate requests must not execute twice. A replay with a different intent digest must fail. A failed or uncertain transaction must not leave an approval consumed without a traceable execution outcome; define recovery semantics before enabling actions.

The current append-only audit trigger is useful defense in depth, but the service-role credential remains highly privileged. Only narrowly scoped server code may write DCC tables; audit records must never include student, parent, teacher, health, attendance, grades, or private-chat content.

## 6. Required test matrix before implementation release

- Missing, malformed, expired, wrong-project, and revoked Auth token → deny.
- Valid Auth user without operator grant → deny.
- Pending, disabled, or revoked operator → deny immediately.
- AAL1 or no MFA → deny; AAL2 → proceed to grant checks.
- Teacher/admin/super_admin custom session token supplied as bearer → deny.
- Client-supplied actor, role, capability, school, target owner, or approval object → ignored/rejected.
- Inactive or cross-scope target → deny.
- Approver self-approval, missing capability, inactive grant, or out-of-scope approval → deny.
- Expired, consumed, altered, wrong-target, wrong-school, or wrong-digest approval → deny.
- Two concurrent identical executions → at most one action execution.
- Same idempotency key with different intent → conflict/deny.
- Audit append-only, redaction, correlation, and failure-path tests.
- Multi-tenant negative tests proving School A cannot read or mutate School B data.
- Edge Function secrets absent, Auth unavailable, database unavailable, or policy missing → fail closed.

## 7. Explicit non-goals and release gates

This ADR does **not**:

- apply the DCC migration to production;
- create or activate any Supabase Auth operator;
- enable any action in the registry;
- create a DCC endpoint or UI;
- grant a teacher, school admin, or current account platform-owner privileges;
- authorize data export, billing mutation, refunds, production deploys, or school impersonation;
- expose tenant/student/parent/staff personal data to DCC analytics.

Implementation must be split into reviewed PRs: (A) Auth/MFA verification adapter and negative tests, (B) operator provisioning and lifecycle, (C) atomic approval/idempotency/audit repository, (D) sandbox-only action executor. Each stage must pass CI and isolated staging tests. Production migration, secrets, operator activation, and action enablement require separate explicit release approval.

## 8. Acceptance criteria for this decision record

- The school-user custom session is explicitly excluded from DCC authentication.
- Dedicated Supabase Auth identity and AAL2 are the required operator authentication model.
- The server owns actor identity, grants, policy, target resolution, and approval lookup.
- Fail-closed behavior and the no-production-change boundary are explicit.
- No action is enabled by this documentation change.
