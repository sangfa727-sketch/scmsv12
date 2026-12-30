# SCMS v12 Backup and Restore

**Status: PROCEDURE DESIGN — implementation and restore drill required.**

## Data classes to protect

1. PostgreSQL database: schema, tenant data, Auth-related database records, migration history, and required extensions.
2. Supabase Storage: bucket configuration, object bytes, object metadata, and access policies.
3. Edge Functions: source code, deployment configuration, and non-secret environment-variable names.
4. Auth configuration: providers, redirect URLs, SMTP settings, JWT/issuer configuration, and other platform settings.
5. Application source: Git repository, release commit, dependency lockfiles, and build artifacts.
6. Operational secrets: stored only in a secure secret manager; never place raw values in backups committed to Git.

## Backup policy to define

Record an owner-approved policy for:
- backup frequency and retention;
- encrypted off-host storage;
- database point-in-time recovery availability;
- Storage object backup and integrity checks;
- encryption key custody and rotation;
- RPO (maximum acceptable data loss);
- RTO (maximum acceptable recovery time);
- backup access audit and deletion lifecycle.

Do not invent a retention or RPO/RTO commitment without an operational decision.

## Restore sequence

1. Provision an isolated recovery environment with compatible PostgreSQL/Supabase versions.
2. Restore the database using the provider-supported procedure.
3. Verify extensions, roles, grants, functions, triggers, policies, and migration history.
4. Restore Storage buckets and object bytes; compare object counts and checksums.
5. Restore Edge Functions and required environment variables from the secret manager.
6. Restore Auth provider settings and redirect URLs.
7. Deploy the exact Git release commit and install dependencies from lockfiles.
8. Run smoke tests for login, school tenant boundaries, teacher class assignment, student, admission, and Parent Portal flows.
9. Verify signed photo URLs and private bucket authorization.
10. Record results, recovery duration, data loss window, and unresolved gaps.

## Required restore drill evidence

- [ ] Backup source and timestamp.
- [ ] Target platform/version.
- [ ] Database restore exit status and integrity checks.
- [ ] Storage object count and checksum comparison.
- [ ] Auth and Edge Function verification.
- [ ] Tenant isolation and permission tests.
- [ ] Application smoke test report.
- [ ] Measured RPO/RTO.
- [ ] Reviewer and date.

A backup is not considered reliable until a clean restore has been completed and verified. Production backup or restore actions require explicit approval.
