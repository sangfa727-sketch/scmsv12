# SCMS v12 Production Security Audit — Storage Privacy and Edge Deployment Drift (2026-11-02)

## Scope and safety

- Live Supabase project: `rszgbryucqwmrdbsgwbb`.
- Read-only inspection of `storage.buckets`, `pg_policies`, role table privileges, active Edge Function inventory, deployed function source and GitHub `main` source.
- No Storage object was listed, downloaded or opened. No real student/admission photo or personal data was accessed.
- No Storage policy/bucket setting, Edge Function, migration, database row, app code or n8n workflow was changed.

## 1. Confirmed student/admission photo public-read configuration

Live bucket configuration:
- `student-photos`: `public=true`, 3 MiB limit, JPEG/PNG/WebP.
- `school-assets`: `public=true`, 5 MiB limit, JPEG/PNG/WebP.

Live Storage object policies:
- `public read student photos`: PERMISSIVE SELECT, role `public`, predicate `bucket_id = 'student-photos'`.
- `public read school assets`: PERMISSIVE SELECT, role `public`, predicate `bucket_id = 'school-assets'`.

Live table privileges on `storage.objects`:
- anon: SELECT, INSERT and UPDATE privileges present.
- authenticated: SELECT, INSERT and UPDATE privileges present.
- The observed RLS policy set contains only the two bucket-wide public SELECT policies; no public INSERT/UPDATE policy was observed in this result.

Security impact:
- Student and admission images are stored in the `student-photos` bucket by `upload-school-asset`.
- Since this bucket is public and the object SELECT policy applies to PUBLIC, the storage access model does not enforce the per-student/per-admission checks used by the signed-URL Edge Functions for direct object retrieval.
- The signed-URL handlers and authorization RPCs can restrict URL issuance, but they cannot make an object private while the underlying bucket remains public.
- Public SELECT policy plus anon SELECT privilege also makes object metadata/listing a likely exposure path; whether the deployed Storage list endpoint exposes every object name must be confirmed in an isolated test, not by listing live personal-photo objects.
- This is a **CONFIRMED-STATIC privacy exposure configuration**. No live photo was fetched and no runtime data disclosure was demonstrated.
- The intended policy needs a product decision, but the presence of per-ID authorization RPCs and private/no-store signed-URL responses suggests the photo access model should be private. Do not assume a cache-header fix alone solves this.

Required remediation design (not implemented):
1. Treat `student-photos` as private; remove PUBLIC read policy and set bucket `public=false` only after validating every frontend and external consumer.
2. Use short-lived signed URLs for teacher and parent views; preserve parent session checks and teacher permission checks.
3. Ensure public school website/gallery assets use a separate public bucket or explicit allowlisted public objects; do not mix student/admission photos with public school assets.
4. Audit existing `photo_url` values, legacy object paths, migration/backfill and rollback plan in a disposable environment.
5. Add anonymous direct-object GET and object-list denial tests plus authorized teacher/parent signed-URL tests before a controlled rollout.
6. Keep production bucket/policy changes behind explicit user approval; none were made during this audit.

## 2. Live Edge Function vs repository source drift

Active live Edge Functions (from project inventory):
- `google-login` v3 — ACTIVE, `verify_jwt=false`.
- `parent-google-login` v3 — ACTIVE, `verify_jwt=false`.
- `upload-school-asset` v6 — ACTIVE, `verify_jwt=false`.
- `student-photo-signed-urls` v2 — ACTIVE, `verify_jwt=false`.
- `admission-photo-signed-urls` v2 — ACTIVE, `verify_jwt=false`.

Repository `main` `supabase/functions/` directory contains:
- `admission-photo-signed-urls`
- `parent-google-login`
- `public-admission-submit`
- `student-photo-signed-urls`
- `upload-school-asset`

Observed drift:
1. **Live-only `google-login`:** active deployed function is not present in the repository's `supabase/functions/` directory listing. Its source is therefore not represented in that deployment source tree; the live handler is a critical service-role authentication boundary. Locate/version-control its exact deployed source before any future edit/deploy.
2. **Repo-only `public-admission-submit`:** present in `main`, but absent from the active live Edge Function inventory. Its public website admission path is not shown as deployed under this function slug. Trace the actual production caller for service-role-only `rpc_website_admission_submit`; do not assume the repository function is live.
3. **`upload-school-asset` code drift:** deployed v6 source sets `Cache-Control: public, max-age=31536000, immutable` for all asset kinds, including student/admission photos, and returns a public object URL. Repository `main` source (blob `23f4bb05dc349a5042662a4f5af0cfb0fe01b709`) has a later conditional cache policy: student/admission photos use `private, no-store`; school branding uses long-lived public caching. The deployed v6 source and repository source are not equivalent.
4. The live student/admission signed-URL handlers were inspected and use private/no-store responses with 300-second signed URLs. This does not compensate for the public `student-photos` bucket.
5. All five active Edge Functions report `verify_jwt=false`. This is not independently a vulnerability: the handlers implement Google ID token or SCMS custom-session checks. It does mean each handler's custom authentication is the security boundary and must be covered by tests.

## 3. Priorities

1. **Critical privacy priority:** decide and plan a safe private-bucket migration for `student-photos`; do not change production settings without explicit approval.
2. Reconcile live Edge Function inventory to GitHub: recover/version-control live `google-login`; explain why `public-admission-submit` is not deployed; record deployed versions and source hashes.
3. Deploy source parity only after a reviewed PR, CI Green and explicit approval. Do not assume the GitHub `main` implementation is what Production is running.
4. Keep student/admission photo consumers compatible with short-lived signed URLs and test parent/teacher isolation.
5. Treat the deployed upload function's year-long public cache metadata as an additional privacy risk while the bucket is public. Existing objects may retain metadata until explicitly migrated/replaced; no object metadata was read during this audit.

## Verification status

- Bucket public flags, object policies and role privileges inspected: YES.
- Live Edge Function inventory and deployed source read: YES.
- GitHub function directory and relevant source files inspected: YES.
- Actual object listing/download or anonymous GET: NOT TESTED (intentionally not performed against real personal data).
- Edge deployment parity test: NOT TESTED.
- Production Storage/Edge configuration changed: NO.
- CI Green: NOT VERIFIED.
