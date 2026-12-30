# SCMS v12 — School Class Management System

SCMS v12 is a multi-tenant school management application. This repository is the **canonical source of truth** for application code, database migrations, security policies, tests, and deployment/recovery instructions.

> **Scope note:** The active product scope is Web Student, Admission, and Parent Portal. Telegram Native/TWA entry points are deliberately disabled and are not part of the current delivery scope. AI capabilities remain a planned product scope; do not remove or silently close their work.

## Repository principles

- Make changes through reviewed pull requests; keep `main` deployable.
- Database changes are versioned under `supabase/migrations/`. Manual-only production operations belong under `scripts/rollouts/` and must never be auto-applied by CI.
- Never commit credentials, private keys, service-role keys, production dumps, or real student/parent data.
- Enforce tenant, role, class, subject, and record-level permissions at the database/API boundary. UI hiding is not authorization.
- Production database, Storage, Edge Function, and deployment changes require their own explicit approval and documented postflight verification.
- CI green is necessary, not sufficient: review the full diff, migration impact, security boundaries, and rollback/recovery implications.

## Product areas

The application includes school administration workflows such as students, attendance, academics, homework, daily reports, communication, billing, admissions, library, transport, health, and parent-facing workflows. The current repository tree and implementation are authoritative; this README must be updated when the actual module inventory changes.

## Architecture overview

```text
Browser
  ├── Student / School Web Application (index.html + js/ + root stylesheets)
  ├── Admission workflows
  └── Parent Portal (parent.html)
          |
          v
Supabase API / RPC / Auth / Storage / Edge Functions
          |
          v
PostgreSQL (tenant-scoped data, permissions, migrations)
```

The frontend is not a security boundary. Sensitive reads and writes must be authorized server-side, with school/tenant and assigned-class scope enforced for every request. Photo delivery uses short-lived signed URLs and authorization-aware resolver functions; long-lived public photo URLs must not be exposed in browser-facing RPC payloads.

## Repository map

| Path | Responsibility |
|---|---|
| `index.html`, `parent.html` | Main web application and Parent Portal entry points |
| `js/` | Frontend modules and localization bundles (`js/i18n/`) |
| Root `*.css` and `style.css` | Main application stylesheets |
| `school-website/` | Public school website, publishing, and admission intake surfaces |
| `supabase/migrations/` | Ordered, versioned database migrations |
| `supabase/functions/` | Six checked-in Supabase Edge Functions |
| `school-website/db/` and `db_migration.sql` | Additional SQL/schema assets; review their application order separately |
| `scripts/rollouts/` | Explicitly approved, manual-only production rollout scripts |
| `test/` | Unit, integration, and PostgreSQL runtime tests |
| `.github/workflows/` | CI and automated verification |
| `docs/` | Architecture, operations, deployment, security, and recovery documentation |

## Development and verification

Use Node.js compatible with the Capacitor 6 toolchain. **There is currently no committed npm lockfile**, so a reproducible `npm ci` install is not available yet. For local checks only:

```bash
npm install
npm test
```

The current `npm test` script runs JavaScript syntax, static unit, and regression-contract tests. PostgreSQL runtime and browser E2E coverage are separate CI jobs; the local command above does not replace them. There is currently no dedicated production web build script. These are portability gaps to close before self-hosting.

Before merging:
1. Confirm the PR targets `main` and has no unrelated changes.
2. Run all required CI jobs; investigate failures and skips.
3. Audit SQL changes for tenant scope, authorization, grants, SECURITY DEFINER search_path, and data minimization.
4. Verify frontend/API contract compatibility and regression coverage.
5. Review secrets, dependency changes, and deployment side effects.
6. Obtain explicit merge approval.

## Environments and secrets

- Keep environment-specific values outside source control.
- Commit only a sanitized `.env.example` after validating actual variable names and whether each value is public or secret.
- Never expose Supabase `service_role`, database passwords, JWT signing secrets, OAuth client secrets, private keys, or production access tokens in browser bundles or Git.
- Public browser configuration (for example, project URL and publishable/anon key) is not a substitute for database authorization.
- Maintain separate secret sets for each deployment environment and rotate any credential that was ever committed.

## Deployment

The repository currently contains a `package.json` with a local static-server script and Capacitor commands, but no committed npm lockfile or dedicated production build script. No Dockerfile, Compose file, Vercel configuration, or root `.env.example` was found in the current repository tree. The exact runtime/deployment contract must be completed before self-hosting.

The current hosted deployment is managed independently from source control. Do not trigger Production deployment as a side effect of documentation or infrastructure work.

A self-hosted deployment is **not yet declared ready** by this document. Before claiming portability, the repository must contain and verify:
- a reproducible frontend build/serve configuration;
- pinned runtime and dependency versions;
- a production web-server/container definition and health check;
- reverse-proxy/TLS and security-header configuration;
- a complete environment-variable reference;
- Supabase deployment instructions for database migrations, Auth, Storage, and Edge Functions;
- backup, restore, and disaster-recovery procedures;
- CI tests that build the container and validate deployment configuration.

See [Self-hosting readiness](docs/operations/self-hosting.md), [Environment configuration](docs/operations/environment-configuration.md), and [Backup and restore](docs/operations/backup-restore.md). These documents distinguish implemented assets from outstanding work.

## Database change policy

- There are currently 197 SQL migration files. Two legacy filenames do not follow the 14-digit timestamp convention; migration history/order needs an explicit reconciliation audit before automating deployment.
- Add future schema changes as new timestamped migrations; do not edit an already-applied migration.
- Preserve migration history and investigate version drift instead of manually rewriting history.
- Do not put manual production rollout scripts in the automatic migration directory.
- Test migrations against disposable PostgreSQL in CI, then separately verify production preflight and postflight under explicit approval.
- Backups must be verified by restore tests; a successful backup command alone is not proof of recoverability.

## Security and privacy

Student and parent records, photos, admissions, and health-related records are sensitive. Follow least privilege, deny-by-default authorization, school isolation, assigned-class restrictions, short-lived photo URLs, no-store response headers, audit logging, and data minimization. Never use real production data in test fixtures or public examples.

## Current known operational boundary

The `student-photos` Storage bucket is currently public in Production according to the latest audit. A manual-only private-bucket rollout exists under `scripts/rollouts/`; it has **not** been applied. Do not infer that merging application code makes the bucket private. Review the cache/CDN invalidation plan and obtain separate explicit Production approval before running it.

## Versioning

The application package currently reports version `12.0.0`. Keep package version, release notes, schema changes, and deployment metadata aligned as release automation is introduced.
