# SCMS v12 — First-login Runtime Test Coverage Gap (2026-11-02)

## Review scope

Read-only review of the existing test inventory and representative disposable PostgreSQL harnesses on GitHub main. No tests were run and no source/test files were changed.

## Existing test infrastructure verified

- npm test runs JavaScript syntax checks, unit tests and regression-contract tests.
- npm run test:e2e invokes Playwright.
- .github/workflows/test.yml contains disposable PostgreSQL service jobs.
- Existing SQL harnesses include:
  - test/db/session_tenant_binding_runtime_test.sql
  - test/db/rpc_session_identity_binding_runtime_test.sql
  - test/db/health_rpc_dedicated_permissions_runtime_test.sql
  - test/db/billing_session_identity_runtime_test.sql
- Existing tests exercise session identity, school/role binding, inactive teachers, tenant-scoped writes, health permissions, and billing helper identity.

## Coverage gap

The reviewed runtime harnesses do not establish a first-login restriction. In particular:
- The session fixture schemas do not include a must_change_password column in the reviewed tenant-binding harness.
- The reviewed assertions cover stale school/role, inactive identity, and permission overrides, not a teacher whose first-login flag remains true.
- The health runtime harness validates health permission scope, but does not establish that first-login state blocks health reads/writes.
- The billing runtime harness validates shared billing session identity, but does not establish first-login denial.
- The existing GitHub Actions workflow's PostgreSQL jobs are not evidence that a first-login scenario is covered unless a dedicated test and assertion exist.

This is a test coverage gap, not evidence that the CI workflow is failing. No test run was performed during this review.

## Required isolated runtime test cases

A future dedicated test must apply the real first-login and relevant helper migrations in a disposable PostgreSQL instance, not a hand-written approximation of the production function bodies. It should prove:

1. must_change_password=true can call only the password-change path and safe logout/session termination.
2. Bootstrap and all sensitive reads (students, health, billing, chat, admissions, website administration) are denied or return only the minimum password-change context.
3. All business writes and privileged admin actions are denied.
4. must_change_password=false retains existing role/permission behavior.
5. School A first-login state cannot affect School B sessions.
6. Password change clears the flag and permits subsequent authorized access.
7. Expired, revoked, inactive, role-mismatched and school-mismatched sessions remain denied.
8. Teacher-card login, email/password login, login-name/password login and Google login all enter the same first-login enforcement boundary.
9. Concurrent calls cannot race a first-login session into a business action while password change is in progress.
10. AI execution authorization and confirmation paths fail closed while first-login is required.

## CI integration requirement

Add a dedicated PostgreSQL runtime job in .github/workflows/test.yml that runs the new first-login harness against disposable PostgreSQL. CI must report the dedicated job as successful; static grep tests alone are insufficient. Preserve all existing session, permission and tenant-isolation regression tests.

## Verification status

- Existing PostgreSQL test infrastructure: VERIFIED by source inspection.
- Representative tenant/health/billing runtime harnesses: INSPECTED.
- Dedicated first-login runtime test: NOT FOUND in reviewed test set.
- First-login runtime behavior: NOT TESTED.
- CI Green: NOT VERIFIED.
- Code/CI/production changes: NONE.