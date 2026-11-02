# SCMS v12 — Service-role Caller Trace & Live n8n Reconciliation (2026-11-02)

## Scope

Read-only review across:
- Live Supabase project `rszgbryucqwmrdbsgwbb` function definitions and ACLs.
- Live Supabase Edge Function inventory/source.
- GitHub `sangfa727-sketch/scmsv12` source and migrations.
- GitHub `sangfa727-sketch/scmsv12-n8n` workflow exports/contracts.
- Connected live n8n workflow inventory and active published graph.

No workflow was executed, edited, published or unpublished. No credentials were retrieved or printed. No RPC was invoked with real or dummy arguments. No database, Storage, Edge Function or workflow configuration was changed.

## 1. Live n8n Production Core

Connected n8n currently reports:
- Production Core: `SCMS v12 AI Automation — Production Core (DeepSeek, guarded)`
- Workflow ID: `57DeEQ1Vbmei0KZN`
- Active: `true`
- Current draft: 33 nodes
- Published active graph: 32 nodes
- Current draft version ID: `bfaa6752-c0c5-44bd-9a86-2badd0334279`
- Active published version ID: `742edda9-40fd-4bb1-8754-243eb38625c3`
- Sandbox PR #9 copy: inactive, 48-node candidate.

The published active graph was inspected without printing credential values. Its HTTP nodes call:
- `rpc_web_session_verify`
- `rpc_get_chat_messages`
- dynamic canonical entity resolver RPC
- dynamic canonical authorized business RPC
- `rpc_ai_confirmation_create`
- `rpc_ai_confirmation_consume`
- `rpc_ai_confirmation_cancel`

The active action catalog uses session-bound contracts. Examples:
- Attendance save action: `rpc_save_attendance` with business args `p_class, p_date, p_records`; the dispatcher injects `p_session_token`.
- School config action: `rpc_update_school_config_web` with `p_patch`; it does not use legacy `rpc_update_school_config(p_school_id,p_patch)`.
- The active catalog does not include `rpc_approve_school`, `rpc_reject_school`, legacy `rpc_save_attendance` overloads, `rpc_generate_school_id`, or the legacy school config helpers.
- Current Production Core's business dispatch sends session token in the RPC body and uses the anon API-key boundary; it is not configured to use service_role for business RPC execution. Credential values were not exposed in this report.

Interpretation:
- The current active n8n workflow is materially safer than the legacy workflow export regarding these privileged RPCs.
- Draft/published node-count difference (33 vs 32) is real. Do not treat draft node count as production-published count.
- The workflow's active status is verified from connected n8n metadata; no execution was triggered.

## 2. Parent login rate-limit trusted caller — verified

Live `parent-google-login` Edge Function v3:
- Calls service-role-only `rpc_parent_login_rate_limit` for IP and Google-verified email HMAC keys.
- Uses 900-second windows; maximums are 30 IP attempts and 10 verified-email attempts.
- Requires `allowed` to be a boolean result.
- If the rate-limit RPC fails, returns HTTP 503; it does not continue to the parent login RPC. This is fail-closed.
- Calls service-role-only `rpc_parent_google_login` only after Google audience/issuer/email verification and rate-limit checks.
- Function is active in Supabase inventory. Its `verify_jwt=false` setting is paired with custom Google ID-token verification and the server-side service-role call.

This is a verified, intended trusted caller path. Runtime abuse/race tests remain NOT TESTED.

## 3. Public admission submit — repository caller exists, live caller missing

GitHub `main` includes `supabase/functions/public-admission-submit/index.ts`.
It:
- validates HTTPS Origin against the active hostname registry using service-role-only `rpc_website_site_origin_allowed`;
- bounds request body and validates JSON;
- HMACs a trusted request identity;
- calls service-role-only `rpc_website_admission_submit`;
- maps backend failures to safe HTTP responses.

However, the live Supabase Edge Function inventory contains no `public-admission-submit` function. The corresponding function exists in GitHub source but is not listed as active/deployed in the live project inventory. Therefore:
- the trusted caller is verified in source, not verified in production;
- public admission submission's production path is unverified;
- do not claim the public admission submit endpoint is operational until its actual production caller is located and tested.
- No deployment was performed.

## 4. School approval / rejection — no live trusted caller identified

Live:
- `rpc_approve_school(p_school_id)`: SECURITY DEFINER, EXECUTE only for service_role/postgres; updates school status and creates/updates Admin teacher.
- `rpc_reject_school(p_school_id,p_reason)`: SECURITY DEFINER, EXECUTE only for service_role/postgres; changes school status.

Source-level properties:
- Neither RPC authenticates an admin/session internally.
- Both trust the caller to enforce the privileged system boundary.
- The AI Capability Matrix explicitly excludes both, requiring a secure session wrapper or explicit system boundary.
- Current active n8n Production Core does not include either function.
- Live Edge Function inventory contains no obvious school-approval Edge Function.
- No trusted live caller was identified in the reviewed GitHub SCMS and n8n sources.

Classification: **Privileged service-role RPCs with no verified current caller**. Keep excluded from AI and ordinary client access. Do not expose them through a generic RPC dispatcher. Their continued necessity and retirement/wrapper plan need separate review.

## 5. Legacy attendance and school configuration RPCs

Live legacy attendance overloads:
- `rpc_save_attendance(p_school_id,p_class,p_date,p_teacher_tg,p_records)`
- `rpc_save_attendance(p_school_id,p_teacher_id,p_class,p_date,p_records)`

Both are SECURITY DEFINER and service_role-only. Their bodies trust caller-supplied school/teacher IDs and do not bind them to a teacher session or check class permission. One deletes and recreates class/date attendance; the other upserts attendance rows.

Current safe path:
- `rpc_save_attendance(p_session_token,p_class,p_date,p_records)` checks active teacher, exact session school/role parity, `attendance.edit`, and validates every student is active and belongs to the requested class in the caller's school.
- Manual web UI `js/02D_api_attendance.js` calls the session-bound signature.
- Current active n8n Production Core action catalog also calls the session-bound signature and injects the session token.

Legacy workflow export:
- GitHub n8n repository contains `SCMS v11.5 - Flexible export + smarter AI.json` (327 nodes, export JSON metadata says `active=true`; this is not proof that the workflow is active in the connected n8n instance).
- It contains nodes named `Save Attendance (RPC)`, `TWA: Save Attendance`, `TWA: Update School Config`, and `Try RPC Generate School ID`.
- Those nodes call the legacy service-role-only attendance/config/ID RPCs directly, with hard-coded JWT-shaped header values in the workflow export rather than credential references or session-token arguments. Values have intentionally not been printed.
- Since the target functions are service_role-only, those static JWT-shaped values require urgent secret classification. If they are actual service_role keys, treat the key as exposed in a repository artifact: rotate it through an approved credential-rotation procedure, then update every legitimate server-side consumer. Do not rotate based on assumption alone; first verify the key's role through a secure, non-disclosing credential inventory process.
- The old export is a legacy artifact and is not present in the connected n8n workflow inventory (which currently reports only Production Core, the inactive PR #9 sandbox, and an isolated crypto runtime test). Do not import or reactivate this legacy export.

Legacy school config/ID functions:
- `rpc_update_school_config(p_school_id,p_patch)`, `rpc_seed_default_config(p_school_id)`, `rpc_get_school_config(p_school_id)`, `rpc_get_current_term(p_school_id)`, `rpc_generate_school_id()`, and `rpc_new_student_id` overloads are service_role-only in the inspected ACL.
- These functions do not bind arbitrary supplied school IDs to a teacher session.
- The current active AI action catalog uses session-bound `rpc_update_school_config_web`, not the legacy helper.
- The legacy v11.5 export contains direct calls to `rpc_update_school_config` and `rpc_generate_school_id`; no current live caller was verified.
- Do not map these legacy signatures into the AI registry.

## 6. Other service-role-only operations

- `rpc_parent_google_login`: verified caller is active `parent-google-login` Edge Function after Google token verification and rate limiting.
- `rpc_parent_login_rate_limit`: verified caller is the same Edge Function; failure is fail-closed.
- `rpc_website_site_origin_allowed` and `rpc_website_admission_submit`: intended caller exists in GitHub Edge Function source, but the function slug is absent from the live Edge inventory.
- `rpc_chat_send`: service_role-only; current active AI workflow uses teacher-session `rpc_get_chat_messages` for history and does not include this legacy direct insert RPC in its action catalog.
- `rpc_bootstrap`: service_role-only legacy bootstrap path; current active AI workflow is not a bootstrap workflow. Legacy native/TWA and Telegram entry points were revoked in migration `20261017182335_disable_native_twa_and_telegram_entrypoints.sql`.
- `rpc_update_school_config`, `rpc_seed_default_config`, `rpc_get_school_config`, `rpc_get_current_term`, `rpc_generate_school_id`, `rpc_new_student_id`: no current live trusted caller verified in the inspected active n8n graph or live Edge Function inventory.

## 7. Security decisions and next tests

1. Maintain the current AI dispatcher rule: only canonical registry-authorized session-bound RPCs; never pass service_role to n8n business execution.
2. Quarantine the legacy v11.5 workflow export from re-import/reactivation; verify whether its embedded JWT-shaped key is service_role without disclosing it. Rotate only if confirmed exposed.
3. Keep school approve/reject and legacy attendance/config/ID RPCs excluded until a dedicated trusted caller/system boundary is explicitly designed and audited.
4. Reconcile `public-admission-submit` source with live deployment; verify its actual production route or formally mark the feature unavailable.
5. Build disposable DB tests for both legacy attendance signatures (deny untrusted roles; ensure only approved trusted server boundary can execute), session-bound attendance tenant/class isolation, and rate-limit concurrency/fail-closed behavior.
6. Verify n8n active workflow node count/version and catalog against the latest repository export as a CI/release gate.

## Verification status

- Live Supabase RPC definitions and ACLs inspected: YES.
- Live Edge Function caller for parent rate limit: YES.
- Live n8n Production Core active graph inspected: YES.
- Current AI catalog exclusion of privileged legacy RPCs: YES.
- Legacy export direct-call nodes identified: YES.
- Legacy embedded JWT role cryptographically classified: NOT VERIFIED.
- Public admission submit live caller: NOT VERIFIED.
- School approve/reject live trusted caller: NOT FOUND in inspected surfaces.
- Runtime tests/executions: NOT TESTED.
- Workflow activation/deactivation, credential rotation, DB/Storage changes: NONE.
- CI Green: NOT VERIFIED.
