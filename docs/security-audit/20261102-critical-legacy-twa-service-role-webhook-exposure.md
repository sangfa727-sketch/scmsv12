# Critical Follow-up: Legacy TWA Service-Role Webhook Exposure

**Date:** 2026-11-02  
**Scope:** Static inspection of the checked-in n8n workflow exports in `sangfa727-sketch/scmsv12-n8n`. No webhook was called, no workflow was executed, no credential value is reproduced here, and no deployment/configuration was changed.

## Executive finding

**Critical credential-handling and tenant-boundary concern in the checked-in legacy TWA workflow export.**

File: `SCMS v11.5 - Flexible export + smarter AI.json`  
Workflow export metadata: `active: true`  
Webhook node: `TWA Webhook`, POST path `scms-twa`, CORS allowed origins `*`, authentication not specified in the exported node.  
The webhook connects directly to `TWA Action Router`.

The router includes an `update_school_config` action routed to `TWA: Update School Config`. That HTTP node calls the Supabase service-role-only RPC `rpc_update_school_config` and the exported node contains a literal service-role credential in its request headers. The secret is intentionally not copied into this report.

The request body maps:
- `p_school_id` from `$json.body.school_id`
- `p_patch` from caller-provided `body.data.patch` or `body.patch`

The service-role RPC accepts caller-supplied school ID and arbitrary JSON patch, and the previously inspected database definition has no independent actor/session authorization because the function is restricted to service-role/postgres. The workflow route therefore appears to pass an untrusted webhook body directly into a privileged cross-tenant configuration write.

The SCMS frontend's production config points its TWA webhook to `https://stailla.xyz/webhook/scms-twa`, which matches the exported webhook path. This is strong route correspondence, but it does **not** prove that this exact exported workflow version is currently deployed at that endpoint.

## Risk assessment

1. **Credential exposure:** service-role credential material is embedded in a Git-tracked workflow export. Treat it as compromised until proven rotated/revoked. Check Git history and all forks/caches; removing it only from the latest file does not remove historical exposure.
2. **Unauthenticated privileged webhook:** the exported webhook has no authentication configured and connects directly to the action router. CORS `*` is not an authentication control.
3. **Potential cross-school configuration write:** the privileged RPC receives `school_id` from the request body and patch data from the request body. If the deployed workflow matches this export, a caller able to reach the webhook may be able to target another school's configuration.
4. **Deployment uncertainty:** the export is labeled v11.5 while the frontend source is v12.0. The export's `active: true` is snapshot metadata, not a live n8n activation check. Do not claim exploitation or current production exposure without comparing the deployed workflow ID/version and credential state.

## Required containment — approval needed for changes

- Immediately verify whether the exposed service-role key is still valid. If valid or uncertain, rotate/revoke it through Supabase and update all legitimate server-side consumers through a controlled rollout. Do not paste the key into tickets, chat, or logs.
- Inspect n8n deployment for the exact `scms-twa` webhook workflow ID, active status, last update, and credential reference. Pause the legacy route if it is still active and lacks authentication/tenant authorization.
- Remove the secret from the current workflow export and purge it from Git history where feasible; coordinate force-push/history rewrite and rotate first. Review repository visibility, forks, clones, CI artifacts, and downloaded exports.
- Require webhook authentication (prefer signed requests or a server-to-server credential with rotation), enforce rate limits, and reject unauthenticated requests before the action router.
- Do not trust `school_id` or `teacher_id` from the client body. Derive tenant and actor identity from a verified session/claim on the server, then authorize the requested operation.
- Replace arbitrary config patches with a strict schema and field allowlist at the trusted boundary. Prefer the web-session RPC for teacher-originated web writes; never expose a service-role RPC as a generic public webhook operation.
- Audit logs for unexpected config writes across schools since the credential's possible exposure window. Use metadata and change history; avoid reading student/parent data.

## Telegram RPC caller result

The checked-in `SCMS v12 AI Automation — Production Core.json` export contains the three Telegram RPC names only inside the `Build AI Context` code node's action/context metadata. It is marked `active: false` and has 50 nodes. No executable HTTP node calling those Telegram RPCs was identified in that workflow export. This is not proof that no external caller exists; deployed n8n workflows or other backends remain unverified.

## Evidence boundaries

- The legacy TWA workflow export has 327 nodes, records `active: true`, and contains the `scms-twa` webhook plus the privileged config RPC node.
- The workflow JSON export is not a live n8n deployment query. Current production node state, credential binding, and activation must be independently verified.
- No secret value is included in this report.
- No RPC, webhook, or workflow was executed. No production data was accessed or changed.

## Next actions

1. Treat the service-role key as exposed and request explicit approval for credential rotation / workflow containment if not already handled.
2. Verify the deployed n8n workflow identity and active state for `scms-twa`; compare node definitions against this export.
3. Check the exact n8n webhook auth and upstream guard in production without triggering write actions.
4. Trace the actual Telegram connect/disconnect caller in deployed workflows; the current v12 Production Core export only contains metadata references.
5. Continue the remaining SCMS audit only after the privileged webhook boundary is contained or conclusively shown not deployed.
