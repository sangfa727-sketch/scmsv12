# SCMS v12 — Public Admission Deployment Status Reconciliation (2026-11-02)

## Finding refined

The public admission endpoint is present in GitHub `main` at:
`supabase/functions/public-admission-submit/index.ts`.

The public admission form in `school-website/admission.html` currently sets:
`<meta name="scms-public-website-api-base" content="">`.

The browser code `school-website/admission.js` explicitly refuses to submit when this API base is empty and tells the applicant that online submission is not enabled yet. If configured, it would POST to `/functions/v1/public-admission-submit` with credentials omitted and no browser-side service-role secret.

The contract `school-website/PUBLIC_ADMISSION_CONTRACT.md` also says the current form UI is a safe frontend contract and deliberately does not submit to production database yet. The endpoint's next gate is schema review, isolated test environment, RLS/security tests, endpoint runtime test, CI Green and explicit production migration approval.

Live Supabase Edge Function inventory does not include `public-admission-submit`.

## Correct classification

- This is **not a confirmed broken live production endpoint** because the repository explicitly leaves the API base blank and declares online submission not enabled.
- It is a **planned/not-yet-enabled feature** with server-side implementation source present but no deployed live function.
- The database service-role RPCs `rpc_website_site_origin_allowed` and `rpc_website_admission_submit` are not confirmed to have a live trusted caller. The GitHub Edge Function is the intended caller, but is not deployed.
- The feature must remain disabled until the full public intake boundary, production rate-limit/identity controls, idempotency, school-origin binding and isolated regression tests are verified.

## Source-level positive controls in the intended endpoint

- Requires trusted HTTPS Origin and validates it against active website hostname registry using service_role-only RPC.
- Does not accept client-supplied school_id; hostname is the tenant selector.
- Body size capped at 16,000 characters, JSON object required, honeypot checked.
- Uses HMAC of trusted request identity and a server-side rate-limit salt.
- Calls service-role-only admission submit RPC only after origin validation.
- Returns no-store responses and has safe error mapping.

## Remaining pre-release checks

- Confirm the trusted IP header contract at the deployed edge proxy; source comments require proxy to overwrite forwarded headers.
- Verify distributed rate-limit and replay/idempotency semantics in the database function; in-memory helper modules are explicitly sandbox-only and must not be used as production persistence.
- Run `test/db/public_website_admission_runtime_test.sql` and endpoint unit/runtime tests in disposable CI.
- Verify no direct public access to admission application rows and that acceptance does not auto-create a student.
- Deploy only after explicit approval; no deployment or database change was made.

## Verification status

- GitHub frontend API base is blank: YES.
- Frontend intentionally disables online submission while blank: YES.
- Public admission contract says not production-enabled: YES.
- Live Edge Function absent: YES.
- Runtime endpoint deployment/tests: NOT TESTED / NOT DEPLOYED.
- Production changed: NO.
