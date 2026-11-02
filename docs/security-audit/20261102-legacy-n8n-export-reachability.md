# SCMS v12 Security Follow-up — Legacy n8n Export Reachability (2026-11-02)

## Additional evidence

The GitHub n8n repository's `SCMS v11.5 - Flexible export + smarter AI.json` was parsed read-only and its `connections.main` graph was traversed from trigger nodes.

The following legacy nodes are enabled (not disabled) and reachable from a trigger in that exported workflow:
- `Save Attendance (RPC)`
- `TWA: Save Attendance`
- `TWA: Update School Config`

The node `Try RPC Generate School ID` is present but is not reachable from any trigger in the exported graph.

The reachable nodes call legacy service_role-only RPC signatures and include JWT-shaped values embedded directly in HTTP header expressions; they do not pass a teacher session token in those RPC calls. The target legacy functions' live ACLs grant EXECUTE only to service_role/postgres. This raises a high-confidence concern that the embedded key is a privileged service-role credential, but its JWT role claim has not been independently verified. No key material is reproduced here.

Important deployment boundary:
- The export file's `active=true` metadata is not proof it is deployed/active in the connected n8n instance.
- Connected n8n inventory was queried independently and does not contain this v11.5 workflow. The only SCMS workflows returned were current Production Core (active), PR #9 sandbox (inactive) and an isolated crypto runtime test (inactive).
- Therefore the risky graph is confirmed in a tracked repository export, but its current production runtime activation is NOT confirmed.
- Do not import or reactivate the legacy export.
- Treat the embedded JWT as a suspected secret. Verify its role using a secure, non-disclosing credential process; if it is service_role, rotate it and remove the secret from repository history through an approved incident-response process. Deleting the current file alone does not revoke a leaked key or erase Git history.

## Current Production Core remains separate

The connected live Production Core's published graph has 32 nodes and uses session-bound canonical RPC dispatch. Its current catalog uses the secure Attendance signature and `rpc_update_school_config_web`; it does not include the legacy attendance overloads, `rpc_update_school_config`, `rpc_generate_school_id`, `rpc_approve_school` or `rpc_reject_school`.

No workflow was run or changed during this inspection.
