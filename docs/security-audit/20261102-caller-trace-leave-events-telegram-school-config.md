# Caller Trace Follow-up: Leave, Parent Events, Telegram, School Config

**Date:** 2026-11-02  
**Scope:** Read-only GitHub source inspection on the repository default branch, focused on frontend/API callsites and the repository's Supabase Edge Function inventory. This is a source trace, not proof of deployed runtime behavior.

## Findings

### 1. Leave Requests frontend

- `js/28_leave_requests.js` implements the teacher-facing Leave Requests page.
- It loads through `API.getLeaveRequests()` and submits approve/reject through `API.decideLeaveRequest(id, decision)`.
- The UI requires a confirmation dialog before either decision, shows a toast based on the server response, then re-fetches the list and dashboard notification count. It does not optimistically change the request state.
- The source comment explicitly describes this as manual approve/reject and says it is intentionally not wired to n8n/AI.
- The inspected `js/02D_api_attendance.js` did not contain either API method. The inspected `js/02I_api_resources.js` also did not contain either method. This is an unresolved API implementation/load-order trace, not yet proof that the methods are missing: inspect all script bundles/modules and deployed asset version before concluding.
- The UI does not show a local permission gate around approve/reject; the RPC remains the authoritative security boundary. The UI confirmation dialog is not authorization.

**Next:** Locate the actual definitions of `API.getLeaveRequests` and `API.decideLeaveRequest`, verify which RPCs and parameters they invoke, then map their script inclusion order and role/permission-based page visibility. Compare this with `leave.view` and `leave.approve` enforcement server-side.

### 2. Parent Portal Events frontend

- `js/02H_api_communication.js` defines `API.createParentPortalEvent(data)` and `API.deleteParentPortalEvent(id)`.
- Both call `_webRpc` directly using the current web session token:
  - `rpc_parent_portal_event_create`
  - `rpc_parent_portal_event_delete`
- Create forwards caller-provided class/student/type/title/description/start/end values. The wrapper does not independently verify student/class consistency; that must be enforced in the RPC.
- A direct scan of `parent.html` found no references to either API method or the RPC names. This does not rule out a caller in another JavaScript module or dynamically loaded component.
- The API wrapper does not provide an n8n/TWA fallback for these event operations; it is a web-session RPC path.

**Next:** Trace all JavaScript references to these methods, confirm whether a UI currently exposes them, and verify that any event creation UI limits class/student selection consistently. Keep the server-side class derivation and validation mandatory even if the UI is corrected.

### 3. Telegram service-role RPC caller trace

- The repository's `supabase/functions` directory currently lists only:
  - `admission-photo-signed-urls`
  - `parent-google-login`
  - `public-admission-submit`
  - `student-photo-signed-urls`
  - `upload-school-asset`
- No Telegram-specific Edge Function is present in that directory listing.
- The previously inspected Telegram RPCs remain postgres/service_role-only. No direct anon/authenticated EXECUTE grant was observed.
- No exact caller was identified in the inspected repository source. A caller may exist in the external n8n deployment, another backend, or a separate repository; absence from this repository's current Edge Function directory is not proof that no trusted caller exists.

**Next:** Search the n8n workflow repository and deployed workflow inventory for the three RPC names and inspect the exact node credential and upstream authorization path. Do not expose or retrieve service-role secrets. Verify teacher/session binding and one-time token consumption before treating the RPC contract as safe.

### 4. School config service-role RPC caller trace

- `js/02A_api_core.js` defines `API.updateSchoolConfig(patch)`.
- For web sessions it calls `rpc_update_school_config_web` with the current web session token and patch.
- For non-web/TWA/native paths it calls `twaPost('update_school_config', { patch })`. The shared `twaPost` wrapper injects the current `school_id` and `teacher_id` into the request payload, but these client-supplied identifiers are not a substitute for server-side authentication and tenant authorization.
- The inspected frontend method does not call the service-role-only `rpc_update_school_config(text,jsonb)` directly.
- The same inspected core file contains no call to service-role-only `rpc_get_school_config(text)`.
- The repo's Edge Function inventory does not identify a dedicated school-config Edge Function. The TWA path is therefore a likely external n8n/backend caller, but the exact workflow/node implementation has not yet been traced.

**Next:** Trace the `update_school_config` action through the n8n webhook workflow to the actual database call. Confirm that school ID is derived from a trusted authenticated identity, the patch is field-allowlisted, and no client-supplied school ID can select another tenant. Identify any read caller for `rpc_get_school_config` separately.

## Evidence and limitations

- Read-only source inspection only; no workflow execution, RPC invocation, production row access, deployment, or configuration change.
- The GitHub code-search endpoint returned no exact-name matches during this pass, so direct file inspection was used for the known frontend modules and Edge Function directory.
- Repository source is not proof of deployed frontend, n8n workflow, or Edge Function parity.
- No secrets were requested or read.

## Updated next actions

1. Resolve the actual Leave API method definitions and script loading path.
2. Search all JavaScript modules for Parent Portal Event method callsites; confirm whether any page currently uses them.
3. Trace `update_school_config` TWA action and Telegram RPC calls in `sangfa727-sketch/scmsv12-n8n` and the deployed n8n workflow inventory.
4. Inspect attendance triggers and every attendance writer before proposing leave-approval conflict remediation.
5. Continue audit-only; no code, DB, Edge Function, n8n workflow, PR, or merge changes without explicit approval.
