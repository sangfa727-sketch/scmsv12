# SCMS v12 Environment Configuration

**Status: INVENTORY ONLY — deployment configuration is not yet portable.**

## Current implementation

The current frontend loads `js/00_env.js` before `js/01_config.js`.

- `00_env.js` selects development for localhost, staging for hostnames containing a staging/preview/test/dev label, and production otherwise.
- Development disables backend access.
- Staging requires `window.__SCMS_STAGING_CONFIG__` to be injected before `01_config.js`; it rejects several known Production endpoint values.
- Production currently reads its backend URLs and public client identifiers from a hardcoded `_SCMS_PRODUCTION_CONFIG` object in `js/01_config.js`.
- There is no verified general-purpose Production runtime config injection contract or checked-in root `.env.example`.

## Configuration fields currently present

| Field | Purpose | Classification |
|---|---|---|
| `SUPABASE_URL` | Supabase project endpoint | Public endpoint |
| `SUPABASE_ANON` | Browser publishable/anon key | Public client key; never grants authorization by itself |
| `N8N_WEBHOOK` | Legacy workflow endpoint | Endpoint; review whether still required by active web flows |
| `N8N_BOOTSTRAP` | Legacy bootstrap endpoint | Endpoint; review whether still required by active web flows |
| `N8N_AI_WEBHOOK` | AI workflow endpoint | Endpoint; future AI scope; do not remove |
| `BOT_USERNAME` | Telegram bot identifier | Public identifier; Telegram Native/TWA currently out of scope |
| `GOOGLE_CLIENT_ID` | Google OAuth client identifier | Public client identifier; validate authorized origins/redirect URIs per host |
| `GOOGLE_LOGIN_URL` | Google login Edge Function URL | Public endpoint |
| `SCHOOL_WEBSITE_ENABLED` | School Website feature switch | Non-secret feature flag |
| `VERSION` | Frontend version | Non-secret release metadata |

This table is based on the current frontend configuration source. It is not a complete inventory of every backend/Edge Function secret.

## Required portable configuration design

Before adding Docker or self-host deployment assets:

1. Define a typed runtime configuration schema with required/optional fields and URL validation.
2. Inject configuration at container startup without rebuilding the frontend for each host.
3. Separate public browser configuration from server-only secrets.
4. Never put Supabase service-role keys, database credentials, JWT signing secrets, OAuth client secrets, or n8n credentials in browser runtime config.
5. Define separate host-specific OAuth redirect/origin allowlists.
6. Ensure a missing or malformed configuration fails closed; never silently fall back to Production.
7. Test that local/self-host deployments cannot accidentally reach the existing Production backend.
8. Keep AI endpoint configuration available as a future scope, but disabled unless explicitly configured and authorized.
9. Treat Telegram identifiers as legacy/inactive until that scope is separately approved.

## Open questions to resolve from code/runtime evidence

- Which active Web Student, Admission, Parent Portal, and School Website flows still call the legacy n8n endpoints?
- Are there any additional runtime keys read from `window`, meta tags, or generated config files?
- Which Edge Functions require server-side secrets and what exact names are deployed in Production?
- What is the supported host/origin contract for Google login and Parent Portal callbacks?

Do not publish secret values in this document. Do not use a production key or endpoint as a self-hosting default.
