# SCMS v12 Test Matrix

This is the canonical coverage ledger for automated and manual verification. A test is only marked **PASS** when a recorded run provides evidence. Missing coverage stays **NOT TESTED**; skipped tests are not passes.

## Status definitions

- **PASS** — test ran and met its assertions; link the run/evidence.
- **FAIL** — test ran and an assertion or setup step failed; link the failure evidence.
- **BLOCKED** — a dependency, test account, staging environment, or secret is unavailable.
- **SKIPPED** — intentionally not run for this execution.
- **NOT TESTED** — no verified test evidence exists yet.
- **PARTIAL** — a limited slice was verified; the complete layer is not covered.

## Latest CI evidence

- Main workflow run: [SCMS tests run #3072](https://github.com/sangfa727-sketch/scmsv12/actions/runs/39549021696)
- Tested main commit: `ae836930532e2c01b2736d76f6814a84c9010ca9` (PR #342 merged to main).
- Result: workflow conclusion **SUCCESS**. The run includes PR #342's student/admission photo cache-control and fail-closed fallback regression checks, along with the repository's current security/runtime checks.
- This documentation refresh PR's workflow run: [SCMS tests run #3073](https://github.com/sangfa727-sketch/scmsv12/actions/runs/39565839232), conclusion **SUCCESS** on PR #343's head. This is evidence that the workflow passed for this documentation-only change; it is not new live-Production evidence.
- Scope caveat: a green workflow is evidence only for jobs/tests that actually ran. It does not prove full live Production E2E, private Storage rollout, complete module coverage, or production readiness. Staging E2E and unconfigured authenticated live flows remain unverified unless a run explicitly records them.

## Live Production drift requiring follow-up

- Read-only Supabase inspection found the `student-photos` bucket still has `public=true` and the Storage policy `public read student photos` still allows public SELECT. Signed-URL endpoints alone do not make these objects private.
- Both deployed photo-signing Edge Functions are **ACTIVE**, but their live code does not include the repository's `Cache-Control: private, no-store` response header. The repository versions do include it. The CI regression checks validate repository code; they do not establish that the matching code has been deployed.
- Do not change the bucket, Storage policies, or Edge Functions as part of this test-matrix update. The manual privacy rollout remains gated on migration reconciliation, reviewed function code, authenticated positive/negative E2E checks, and cache/CDN review. Existing cached public copies may not be immediately revocable.
- Read-only Production inspection also found browser/public grants on `public.pg_all_foreign_keys` and `public.tap_funky`; the later repair migration is not reflected in the last observed ledger version. Reconcile before any rollout; no Production migration has been run as part of this review.

## Migration and security regression evidence

- `test/unit/migration-version-uniqueness.test.js` checks uniqueness of 14-digit timestamp prefixes for convention-compliant migration filenames.
- `test/unit/diagnostic-view-grants.test.js` checks the diagnostic-view repair migration's guards, scope, transaction boundaries, and runtime harness linkage.
- `test/db/public_diagnostic_view_grants_runtime_test.sql` exercises revocation of browser-role privileges on `public.pg_all_foreign_keys` and `public.tap_funky`, preserves `service_role` SELECT, tests absent-object portability, and re-runs the migration for idempotence.
- These are repository/CI regression checks. They do not establish that the diagnostic grant repair has been applied to Production. The latest Production migration-ledger version previously observed was `20261019053546`; reconcile the live ledger before any migration rollout.

## Test layers

| Layer | Required coverage | Current status |
|---|---|---|
| UI | Route/page renders, controls, navigation, empty/error states | PARTIAL — homepage/page-shell assertions and selected mocked chat UI flows |
| Functional | Validation, create/read/update/delete, filters, exports, workflows | PARTIAL — selected mocked Staff Chat flows only; other module behavior not verified |
| Integration | Frontend → RPC/API → database; failure handling and persistence | PARTIAL — selected contracts and isolated public Website RLS harness only |
| Security | Authentication, roles/scopes, cross-school isolation, unauthorized requests, secrets exposure | NOT TESTED as a complete matrix |
| Regression | Unit/static/contract tests plus relevant E2E on every PR | PARTIAL — frontend regression tests and local Playwright smoke |
| Staging E2E | Authenticated end-to-end tests against a configured staging environment | SKIPPED in run #2204; staging secrets/environment not validated by that run |

## Module coverage ledger

Every module needs positive, negative, permission, persistence, and regression cases where applicable. **UI PARTIAL means only that the shell exists in the HTML or a selected mocked UI flow was tested; it does not mean all controls or live integrations were verified.**

| Module | UI | Functional | Integration | Security | Regression |
|---|---|---|---|---|---|
| Dashboard | PARTIAL — shell assertion | NOT TESTED | NOT TESTED | NOT TESTED | PARTIAL — shell assertion only |
| Students / Registration / Profiles | PARTIAL — shell assertion | NOT TESTED | NOT TESTED | NOT TESTED | PARTIAL — shell assertion only |
| Attendance | PARTIAL — shell assertion | NOT TESTED | NOT TESTED | NOT TESTED | PARTIAL — shell assertion only |
| Academics / Timetable / Results | PARTIAL — selected shell assertions | NOT TESTED | NOT TESTED | NOT TESTED | PARTIAL — shell assertion only |
| Homework / Daily Reports | PARTIAL — shell assertion | NOT TESTED | NOT TESTED | NOT TESTED | PARTIAL — shell assertion only |
| Communication / Staff Chat | PARTIAL — mocked All Staff, Direct Chat, Announcements, Inquiry, Groups, Departments, AI preview flows | PARTIAL — mocked UI/API-call assertions only | NOT TESTED against live backend | NOT TESTED as a complete matrix | PARTIAL — selected Playwright flows |
| Billing | PARTIAL — shell assertion | NOT TESTED | NOT TESTED | NOT TESTED | PARTIAL — shell assertion only |
| Admissions | PARTIAL — shell assertion | NOT TESTED | NOT TESTED | NOT TESTED | PARTIAL — shell assertion only |
| Library | PARTIAL — shell assertion | NOT TESTED | NOT TESTED | NOT TESTED | PARTIAL — shell assertion only |
| Transport | PARTIAL — shell assertion | NOT TESTED | NOT TESTED | NOT TESTED | PARTIAL — shell assertion only |
| Health | NOT TESTED | NOT TESTED | NOT TESTED | NOT TESTED | NOT TESTED |
| School Website / Public RLS | PARTIAL | PARTIAL | PARTIAL — isolated PostgreSQL RLS harness | PARTIAL — RLS harness only | PARTIAL |
| Developer Control Center / AI actions | NOT TESTED | NOT TESTED | NOT TESTED | NOT TESTED | NOT TESTED |

## Evidence and AI handoff requirements

Each automated run should preserve repository, branch/ref, commit SHA, workflow/run ID, event, timestamp, overall conclusion, test-level results, HTML report, traces/screenshots on failure, relevant server logs, and explicit blocked/untested coverage.

AI summaries must be based on current repository state and run evidence. A successful homepage smoke test or the existence of page-shell elements does not prove business modules or production security work. Mocked API responses do not prove live message delivery or database persistence. Do not include production data or credentials in artifacts.
