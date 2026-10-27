# DCC Trusted Backend Adapter — Readiness Gates

**Status:** Architecture gate; not an executable endpoint and not authorization to deploy.
**Date:** 2026-10-27

## Verified current state

- The frontend is a static web application. Browser code is not a trusted privilege boundary.
- `school-website/server/developer-operator-authorization.js` is a pure policy helper. It explicitly expects a trusted adapter to verify identity, load operator/session/policy/approval records, resolve authoritative tenant targets, and persist audit/approval consumption.
- `school-website/server/developer-action-registry.js` defines the initial DCC actions; all definitions are disabled and `getEnabledDeveloperActionPolicy()` returns no executable policy for them.
- The repository tracks several Supabase Edge Functions, but the currently deployed function inventory does not include a DCC adapter. The existing public login functions use separate flows and must not be repurposed as DCC identity.
- The current inventory does not establish a trusted, provisioned platform-owner identity source or persistent DCC operator directory. Do not infer owner status from email, browser state, user-editable metadata, or a school-portal role.

## Required design

### 1. Identity and session

Before implementation, select and document the trusted identity provider for platform operators. If Supabase Auth is selected, the adapter must validate the bearer token server-side with the Auth service, then load the operator grant from protected server-side storage. JWT claims or browser-supplied fields alone must not grant `platform_owner`.

The operator record must have an immutable user ID, explicit platform/school scope, current status, capabilities, provisioned-by metadata, and revocation timestamp. The adapter must check current operator status on every request; revocation must apply to existing sessions.

### 2. Request contract

The browser may submit only an action ID, bounded action input, target reference, request/idempotency key, and—where required—approval reference and confirmation intent.

Never accept client-provided values as authoritative for:
- actor identity or operator role;
- action policy, risk tier, capability, or enabled status;
- target tenant/school ownership;
- approval status, approver identity, or approval consumption state;
- audit outcome or idempotency reservation state.

### 3. Server execution pipeline

For every request, the adapter must:

1. Enforce method, content type, request-size, and rate limits.
2. Authenticate the token and load the active operator from trusted storage.
3. Resolve an enabled action policy from the server-owned registry. Unknown/disabled actions return a deny response.
4. Resolve the target record and its authoritative tenant scope from the backend, never from request JSON.
5. Validate action input against an action-specific schema and enforce operator scope/capabilities.
6. For risk-gated actions, verify step-up freshness, exact-target confirmation, independent approver identity/capability, expiry, and unconsumed approval state.
7. Atomically reserve the idempotency key and approval consumption where applicable.
8. Persist a redacted audit intent before high-risk side effects; fail closed if the audit write fails.
9. Execute only a specifically implemented action handler; never dynamically dispatch arbitrary function names or SQL.
10. Persist outcome and reconciliation state. Return only minimized, non-secret response fields.

### 4. Persistence requirements

Before a live adapter exists, a separately reviewed sandbox migration must define protected records for:
- operator grants and revocation;
- approvals bound to action, exact target, tenant, intent fingerprint, requester, approver, expiry, and one-time consumption;
- append-only, redacted audit events;
- idempotency reservations and terminal outcomes;
- step-up/session security state, if the chosen identity provider does not already provide a suitable verifiable mechanism.

Tables must use RLS and least-privilege grants. Privileged mutation must be performed through narrowly scoped server code or carefully reviewed database functions. No service-role credential may be present in browser assets. Audit/approval/idempotency state transitions must be atomic for critical actions.

### 5. Required tests before UI integration

- Missing, invalid, expired, revoked, and wrong-audience tokens deny.
- Missing/inactive operator and stale/revoked grants deny.
- A school-scoped operator cannot gain platform scope by changing request data.
- Cross-tenant and mismatched child-resource targets deny.
- Unknown/disabled actions and malformed inputs deny.
- Owner status grants access only to explicitly enabled registered capabilities and never bypasses risk controls.
- Self-approval and unauthorized approvers deny.
- Concurrent reuse of an approval or idempotency key executes a critical action at most once.
- Audit persistence failure prevents high-risk side effects.
- Secrets and sensitive school/student records are absent from responses and audit payloads.
- Existing school login, session, student, attendance, billing, parent/teacher, chat, and public-website regression tests pass in an isolated environment.

## Explicit stop conditions

Do not deploy a DCC function, add production tables/grants, enable any action, or build a UI that implies live control until:
1. the platform-operator identity source and provisioning/recovery process are approved;
2. sandbox schema and rollback plan are reviewed;
3. adapter and persistence tests pass in isolation;
4. the release diff and production-impact assessment are reviewed separately.

This document is an implementation gate, not proof that any DCC capability is currently available.
