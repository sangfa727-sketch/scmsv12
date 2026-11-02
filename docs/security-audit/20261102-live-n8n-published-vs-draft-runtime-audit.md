# Live n8n Runtime Audit: Published AI Workflow vs Draft and Legacy TWA

**Date:** 2026-11-02  
**Scope:** Read-only inspection of the currently connected n8n instance through its workflow inventory and sanitized workflow details, plus the SCMS v12 repository's frontend callsite. No workflow was executed, published, modified, or paused. Credential values were not read or reproduced.

## 1. Connected n8n workflow inventory

The connected n8n instance currently returns four workflows:

| Workflow | Active | Draft nodes | Published nodes |
|---|---:|---:|---:|
| SCMS v12 AI Automation — Production Core (DeepSeek, guarded) | Yes | 33 | 32 |
| [SANDBOX] SCMS v12 AI Execution Gateway — PR #9 | No | 50 | 0 (no active version) |
| SCMS v12 — Isolated Crypto Runtime Test | No | 2 | 0 |
| My workflow | No | 2 | 0 |

No workflow named TWA or containing the legacy `scms-twa` webhook path was returned by the connected instance's full workflow inventory. A separate search for TWA returned zero results.

**Boundary:** This only establishes that the legacy TWA workflow is absent from the currently connected n8n instance. It does not prove that the old `https://stailla.xyz/webhook/scms-twa` endpoint is inactive or does not route to another n8n instance/backend. Verify that endpoint's actual owner and routing separately before treating the legacy exposure as contained.

## 2. Production Core: active version is not the current draft

Workflow ID: `57DeEQ1Vbmei0KZN`  
Current draft version: `bfaa6752-c0c5-44bd-9a86-2badd0334279`  
Published active version: `742edda9-40fd-4bb1-8754-243eb38625c3`  
Last updated: `2026-10-30T11:59:28.196Z`

The workflow is active, but its published graph has 32 nodes while the current draft has 33. The only added draft node is `Recheck Execution Session`; it is connected after `Consume Confirmation RPC` and before `Apply Consumed Confirmation`. That node is **not present in the published active version**.

The draft's `Apply Consumed Confirmation` also contains additional execution-time checks:
- Revalidates the SCMS session after confirmation consumption.
- Compares fresh school/teacher/session scope with the pending confirmation context.
- Recomputes and compares the execution digest from the stored action, RPC, args, scope and risk.
- Rechecks the current local action/RPC pair and confirmation policy.

Those checks are in the current draft only. They must not be described as live production protections until the draft is intentionally published and verified. Publishing is not authorized by this audit.

## 3. Published execution path and authorization model

The published active version contains:
- `WH SCMS AI` webhook: POST `scms/v12/ai`, CORS allowed origin `https://scmsv12.vercel.app`; no n8n webhook authentication setting is present.
- `Verify Session`: calls `rpc_web_session_verify` with the submitted SCMS session token.
- `Session Guard + Context`: requires a recognizable teacher/session identity and derives school/teacher/role context.
- `AI Action Catalog`: supplies the action-to-RPC catalog inside the workflow.
- `Validate AI Action`: checks the requested action against that local catalog and blocks bootstrap/logout/Telegram connection operations and AI Health actions.
- `Persist Confirmation` / `Consume Confirmation RPC`: use the legacy `rpc_ai_confirmation_create` and `rpc_ai_confirmation_consume` path.
- `Execute Secure RPC`: dynamically calls the catalog-selected business RPC and injects the SCMS session token as `p_session_token`.

The published workflow does not contain an HTTP call to `rpc_ai_execution_authorize`, `rpc_ai_execution_reserve`, or `rpc_ai_execution_complete`. Its execution route therefore does not currently use the newer canonical server-side AI execution authorization/reservation contract that was inspected in the database audit. It relies on the workflow's local action catalog, legacy confirmation RPCs, and the target business RPC's own session/permission checks.

This is an implementation-parity and authorization-governance gap, not by itself proof of cross-school access. The business RPC remains the final permission boundary and must be tested against the same manual permission model.

## 4. First-login gate

The published `Verify Session` call returns the session verification result, but `Session Guard + Context` only checks for a valid teacher/session identity and carries school/teacher/role context. It does not reject `must_change_password=true`.

The published AI route therefore has no independent first-login gate before chat/context processing or action dispatch. The previously documented business-RPC first-login gaps make this material: until a shared server-side gate is applied consistently to the underlying RPCs, an account requiring first-login password change may still reach business actions through this route if the relevant RPC also omits the gate.

This is a source-level finding; no live session or business RPC was invoked.

## 5. Action catalog risk labels

The published catalog labels these actions as `risk: read` and `confirmation: false`:
- `parent_submit_leave_request`
- `regenerate_student_qr`
- `telegram_connect_start`
- `telegram_connect_finish`
- `telegram_disconnect`
- `upsert_health_profile`
- `web_logout`

The published validator currently compensates for some of these labels:
- Telegram connect/disconnect and web bootstrap/logout are blocked from ordinary AI chat.
- AI Health actions are blocked pending dedicated Health permission enforcement.
- Parent leave submission and QR regeneration are explicitly force-confirmed in the validator.

The risk metadata is still internally inconsistent and should be corrected at the canonical action-policy source, not only in an n8n code node. The action-level policy must be verified against the database registry and the manual permission matrix before enabling broader dispatch.

## 6. Legacy TWA containment status

The legacy v11.5 workflow export in GitHub still contains the service-role credential and unauthenticated `scms-twa` webhook configuration previously documented. The connected n8n instance does not currently list a matching TWA workflow. Therefore:

- **Confirmed:** the dangerous configuration exists in the checked-in export.
- **Confirmed:** no matching workflow appears in the currently connected n8n inventory.
- **Not confirmed:** whether `stailla.xyz/webhook/scms-twa` is still live or routes to a different n8n instance/backend.
- **Not performed:** key rotation, workflow pause, history rewrite, endpoint request, or production change.

Treat the credential as exposed until rotation/revocation is verified. Removing the legacy workflow from one n8n instance does not revoke a key committed to Git history.

## 7. Next actions

1. Resolve the owner/routing of `stailla.xyz/webhook/scms-twa` without sending a write request; if it is still active, obtain approval for containment and key rotation.
2. Compare the 33-node draft with the 32-node published version and complete a controlled review of the draft-only revalidation changes. Do not publish without explicit approval.
3. Reconcile the published workflow's legacy confirmation route with the canonical `rpc_ai_execution_authorize` / reserve / complete design; do not claim the newer authorization contract is live until wired and verified.
4. Apply the shared first-login gate at the server-side business RPC boundary, preserving the narrow password-change/logout exceptions.
5. Reclassify action risk/confirmation metadata centrally and test every action against manual permission parity.
6. Continue the audit of leave approval concurrency and attendance writers before proposing any production remediation.

## Evidence boundaries

- Workflow inventory and sanitized workflow details were read from the connected n8n instance.
- No execution history, webhook request, student/parent record, secret value, or production database row was accessed.
- No workflow execution, publish, activation/deactivation, credential rotation, GitHub PR, merge, or production mutation occurred.
