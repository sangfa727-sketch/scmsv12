# SCMS v12 — Service-role Credential Exposure Verification (2026-11-02)

## Verified finding

The tracked private repository `sangfa727-sketch/scmsv12-n8n` contains a legacy workflow export:
`SCMS v11.5 - Flexible export + smarter AI.json`.

Three enabled nodes reachable from triggers contain JWT-shaped values in the `apikey` header:
- `Save Attendance (RPC)`
- `TWA: Save Attendance`
- `TWA: Update School Config`

The JWT payloads were decoded locally in memory. No token value or signature was printed or copied into this report. Each payload declares:
- `role = service_role`
- `iss = supabase`
- `exp = 2036-02-12T05:02:47Z`

The payload expiry is in the future relative to the audit date. **The JWT signature was not cryptographically verified against the current project's signing secret, and the token was not sent to Supabase.** Therefore current credential validity is NOT established. Nonetheless, the presence of a future-expiring service_role-claim JWT in a tracked workflow export is a confirmed secret-handling failure and must be treated as a potentially exposed privileged credential pending secure verification.

Repository visibility:
- `scmsv12-n8n`: private.
- `scmsv12`: private.
- This is not confirmed public-internet exposure, but the credential is present in version-controlled content and may be accessible to repository collaborators, integrations, clones, caches, backups and Git history.

## Cross-export scan

The following other current workflow JSON files were scanned for static JWT-shaped `apikey` / `Authorization` values with a decodable `service_role` payload:
- `SCMS v12 AI Automation — Confirmation Gate Hardened Patch.json`
- `SCMS v12 AI Automation — Production Core — Confirmation Gate Patch.json`
- `SCMS v12 AI Automation — Production Core.json`
- `SCMS v12.0 n8 (Auth + _ai + Magic Link).json`

No embedded service_role-claim JWT was found in those four files. This is a bounded scan, not a guarantee that no secret exists elsewhere in repository history, other file types, credentials stores or deployment environments.

## Required incident response

1. **Do not import/reactivate** the legacy v11.5 workflow.
2. Through the Supabase project owner's secure credential inventory, compare the token fingerprint/claims without displaying the secret and determine whether it matches a currently configured or previously issued service-role key. Do not paste the token into chat, logs, issue comments or external JWT decoder websites.
3. If the token is confirmed valid/current or cannot be safely ruled out, rotate the relevant privileged credential using the supported Supabase key-rotation procedure, update legitimate server-side consumers, and verify service health. This requires explicit owner approval and a maintenance/rollback plan.
4. Remove the embedded token from the current workflow file and address Git history exposure through a coordinated history rewrite only after rotation and repository collaborator coordination. Rewriting history alone is not remediation.
5. Search all branches, tags, workflow exports, CI logs/artifacts, local clones and n8n credential stores for the same credential.
6. Preserve least privilege: n8n business actions should use anon API key plus the user's SCMS session token and canonical permission-checked RPCs, not service_role.

## Boundaries

- No credential was transmitted to Supabase or another endpoint.
- No signature verification was attempted with a secret.
- No credential was rotated, deleted, or rewritten.
- No workflow was imported, activated, executed or edited.
- No production system was changed.
