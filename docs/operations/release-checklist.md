# SCMS v12 Release Checklist

## Before release

- [ ] Confirm release scope and exact Git commit.
- [ ] Confirm Main is clean and no unreviewed feature PR is mixed in.
- [ ] Verify dependency lockfile and reproducible install.
- [ ] Run required unit, integration, PostgreSQL runtime, and browser E2E tests.
- [ ] Audit all changed files and generated artifacts.
- [ ] Review database migrations, grants, tenant scope, and migration history.
- [ ] Run secret scanning and dependency vulnerability checks.
- [ ] Confirm frontend/backend/Edge Function contract compatibility.
- [ ] Confirm Storage bucket privacy and photo signed URL behavior.
- [ ] Confirm backup/restore evidence and rollback strategy.
- [ ] Confirm monitoring, logging, and alerting.
- [ ] Obtain explicit Production approval for each Production operation.

## After release

- [ ] Verify deployment commit and health.
- [ ] Smoke-test login, Student, Admission, Parent Portal, and critical workflows.
- [ ] Verify School A/School B isolation and teacher assigned-class boundaries.
- [ ] Verify unauthorized direct RPC/API calls are denied.
- [ ] Verify signed photo URL expiry and unauthorized access denial.
- [ ] Review runtime errors and service health.
- [ ] Record release result, known issues, and follow-up actions.

A green CI result is a gate, not a complete production-readiness claim.
