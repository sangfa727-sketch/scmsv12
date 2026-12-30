# SCMS v12 Self-hosting Readiness

**Status: NOT READY — documentation baseline only.** This guide records the target deployment contract. Do not deploy to a private server until every required artifact below exists and has been tested.

## Target topology

```text
Internet
  |
TLS reverse proxy (Caddy / Nginx)
  |
SCMS web container (static assets + required web routing)
  |
Supabase API endpoint
  ├── Auth
  ├── PostgreSQL + migrations
  ├── Storage
  └── Edge Functions
```

The web container and Supabase backend are separate services. Moving the frontend to a private server does not migrate the Supabase database, Auth users, Storage objects, Edge Functions, secrets, or DNS.

## Required repository artifacts

- [ ] Supported Node/runtime and package-manager versions pinned.
- [ ] Reproducible production build command documented and tested.
- [ ] Production web server configuration with SPA/static route handling.
- [ ] Container build definition and non-root runtime.
- [ ] Compose file with health checks, restart policy, resource limits, and persistent data only where appropriate.
- [ ] TLS reverse-proxy configuration and security headers.
- [ ] Complete environment-variable matrix with classification and rotation instructions.
- [ ] Supabase migration deployment and verification procedure.
- [ ] Edge Function deployment procedure and function inventory.
- [ ] Storage bucket/policy/object migration and integrity verification.
- [ ] Backup/restore and disaster recovery tested from a clean environment.
- [ ] CI container build, smoke test, and configuration validation.

## Deployment sequence (future, after readiness gates)

1. Provision a supported Linux host, firewall, DNS, TLS, monitoring, and backup destination.
2. Install the pinned container runtime.
3. Provision or connect the intended Supabase backend. Decide explicitly between managed Supabase and self-hosted Supabase.
4. Supply secrets through the host secret manager; do not bake secrets into images.
5. Apply reviewed migrations in order and verify migration history.
6. Deploy Edge Functions and verify Auth, RPC, Storage, and signed URL flows.
7. Deploy the web container and run authenticated/unauthenticated smoke tests.
8. Verify tenant isolation, teacher assigned-class limits, Parent Portal, Admission, and photo privacy.
9. Verify backup restoration and document recovery time and recovery point objectives.
10. Switch DNS only after acceptance; keep a tested rollback route.

## Supabase migration decision

SCMS currently depends on Supabase platform capabilities. Self-hosting only the frontend is the lower-risk first step. Self-hosting Supabase itself is a separate infrastructure project requiring compatible versions and operations for PostgreSQL, Auth, Storage, API gateway, Realtime if used, and Edge Runtime. Do not imply that a PostgreSQL dump alone reproduces the whole Supabase service.

## Go-live gates

- [ ] All required files committed and reviewed.
- [ ] CI passes on the exact release commit.
- [ ] Container image builds reproducibly.
- [ ] Production-like smoke tests pass without exposing real data.
- [ ] Database and Storage backups restored successfully.
- [ ] Security review and secret scan pass.
- [ ] Monitoring, alerting, log retention, and incident response are configured.
- [ ] Explicit approval for the target production change is recorded.

Until all gates pass, status remains **NOT READY**.
