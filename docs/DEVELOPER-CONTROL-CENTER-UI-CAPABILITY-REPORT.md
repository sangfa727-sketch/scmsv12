# Developer Control Center UI — Capability and Data Boundary Report

**Status:** Proposed UI contract; no DCC action is enabled by this document.
**Last reviewed:** 2026-10-27
**Related:** `DEVELOPER-CONTROL-CENTER-PLAN.md`, `DEVELOPER-CONTROL-CENTER-ACTION-REGISTRY-MATRIX.md`, `DCC-TRUSTED-BACKEND-ADAPTER-GATES.md`

## Executive status

The DCC should become a private platform-operations console, separate from the School Portal. The current repository has a policy/action foundation, but it does **not** yet establish a production-ready trusted DCC identity, persistent operator directory, execution API, approval store, or audit/idempotency pipeline. The initial registry is intentionally disabled. Therefore, the interface must not display fake live data or imply that a control has changed production.

## UI capability states

Every page, metric, and action must show one of these explicit states:
- **Live / verified:** returned by the trusted backend with source and last-updated time.
- **Sandbox only:** available only against isolated test data.
- **Planned:** design only; no live backend.
- **Unavailable / denied:** backend capability is absent, disabled, stale, or the operator lacks scope.
- **Degraded / unknown:** health source failed or data freshness cannot be established. Never present this as healthy.

No frontend-generated counts, mock data, localStorage role, URL parameter, or hardcoded owner email may be presented as authoritative.

## Navigation and supported future control areas

| DCC area | Intended information to view | Intended controls (only after backend gate) | Current reality |
|---|---|---|---|
| Overview | Verified client totals, active subscriptions, service health, incidents, recent audit summaries | Navigate to underlying records; no direct high-impact mutation | Planned; no verified DCC data endpoint |
| Clients / Schools | Minimal client profile, onboarding state, service status, plan reference | Create/update metadata, suspend/reactivate/archive with risk controls | Action catalog only; no live execution |
| Subscriptions & Billing | Plan, entitlement, renewal dates, invoice/payment status references; never payment secrets | Plan/entitlement changes; refund request routed to payment provider with idempotency and independent approval | Planned; no live DCC billing control |
| CRM & Leads | Lead source, funnel stage, consent and communication preferences | Update lead status, assign follow-up, bounded consent-aware export | Planned; no live DCC CRM control |
| Growth Analytics | Aggregated/de-identified acquisition, activation, retention, usage, conversion and renewal metrics | Filter reports; export only approved privacy-safe datasets | Planned; analytics source and retention policy not yet wired |
| Support | Ticket metadata, assignment, SLA/status and redacted history | Assign/update tickets; request time-limited, customer-authorized support access | Planned; no implicit impersonation or unrestricted student-record access |
| System Health | Service availability, deployment/build status, sanitized errors, incident timeline, data freshness | Acknowledge/assign incidents; run approved read-only diagnostics | Planned; do not claim live health until real probes are connected |
| Security & Audit | Operator status/scope, access denials, approvals, action outcomes, security events | Grant/revoke operator access and export filtered audit only through strong approval controls | Registry and design contracts exist; trusted operator store/audit API not yet implemented |
| Settings & Integrations | Non-secret configuration, integration health, key presence/rotation status without exposing secret values | Allowlisted typed settings; rotate integration credentials write-only; verify connection | Planned; no live DCC settings endpoint |
| Releases & Sessions | Release artifact, environment, commit, CI/deploy status, session inventory metadata | Production release/rollback or session revocation only via approved, separately gated handlers | Release actions remain disabled; no DCC deployment control |

## Data that may be governed by DCC

Initial data scope should be limited to:
- Platform client/school account metadata and operational status.
- Subscription, plan, entitlement, renewal, invoice and payment-provider reference metadata.
- CRM lead information only with purpose limitation, consent and communication preferences.
- Aggregated/de-identified product usage, reliability, support and growth metrics.
- Operator records, approvals, audit events, deployment status and integration health.

Excluded by default from DCC analytics and marketing:
- Student, parent, teacher/staff personal records.
- Health, attendance, grades, academic, disciplinary, private chat and family-link content.
- Passwords, bearer/session tokens, service-role credentials, raw payment credentials and integration secrets.

Access to an excluded data domain must not be added as a general owner convenience. If a separate operational need is approved later, it requires a narrowly scoped purpose, customer authorization where applicable, time limit, independent approval, minimization, audit and dedicated tests.

## Platform Owner: intended authority

A verified, active platform owner should be able to administer every **approved and registered** DCC capability at platform scope. This does not mean arbitrary database access or unrestricted execution. The owner still cannot:
- Bypass authentication, revocation, tenant resolution, risk tier, step-up, explicit confirmation, independent approval, audit, or idempotency.
- Enable unknown actions by editing browser data.
- grant themselves a new operator identity through public signup or client metadata.
- read secrets or unrestricted student/parent/health/academic records.
- execute arbitrary SQL, arbitrary function names, or unregistered workflows from the UI.

## UX and operational requirements

- Private DCC entry and session, separate from School Portal navigation and session state.
- Responsive premium enterprise layout: compact sidebar on desktop; mobile-first cards and clear back navigation on mobile.
- Persistent environment badge (sandbox/staging/production) sourced from trusted deployment configuration, not a query parameter.
- Global search must search only authorized data; filters and pagination must be server-enforced.
- Every mutation preview shows exact target, before/after, impact, reason, risk, required approver, and rollback/reconciliation status.
- Destructive actions require re-authentication/step-up and a second authorized approver when policy requires it. No one-click bulk delete.
- Every page includes loading, empty, denied, stale, error, and last-updated states. Failures must not fall back to fabricated sample data.
- Keyboard accessibility, clear contrast, auditable confirmation, bounded exports, and sensitive-field redaction.

## Delivery order

1. Complete and verify the current DCC architecture/readiness PR before opening another PR.
2. Approve operator identity, provisioning, MFA/recovery, revocation and scope model.
3. Design and review isolated persistence schema for operator grants, approvals, audit and idempotency.
4. Implement trusted read-only health/overview endpoints and tests first; wire UI only to verified sources.
5. Implement read-only client/subscription metadata under explicit scope and prove tenant isolation.
6. Add operator management and reversible actions with audit/idempotency.
7. Add R2/R3 operations, billing, integration changes, exports and releases only after independent approval and rollback tests.
8. Add consent-aware CRM and aggregate growth analytics, then AI recommendations. AI may recommend but cannot bypass the same policy API.

## Acceptance criteria

- No page claims a capability is live without a real trusted source and freshness timestamp.
- Anonymous, school admin, teacher, parent, expired session, revoked operator and wrong-scope operator cannot use DCC.
- Owner can use all explicitly enabled registered capabilities, while high-risk gates still apply.
- Cross-school targets, unknown actions, malformed inputs, stale approvals and replayed idempotency keys deny safely.
- Critical actions execute at most once under concurrency and fail closed if audit/approval persistence fails.
- Production deployment, grants, migrations, and action enablement remain separate release approvals.
