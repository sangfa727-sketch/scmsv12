# SCMS v12 Comprehensive Engineering Audit Ledger

> Durable, append-only audit ledger on branch audit/scms-comprehensive-engineering-ledger.
> Audit documentation only; this branch is not a deployment branch and has no PR.
> Preserve prior PASS evidence. Revalidate changed sources and mark affected records STALE rather than deleting history.

## Ledger policy

- PASS = independently evidenced for the stated scope.
- FAIL = reproducible defect or unsafe live state.
- BLOCKED = cannot safely verify or roll out.
- NOT TESTED = no valid test evidence.
- Evidence classes: LIVE-READ, REPO-STATIC, CI-ISOLATED, BROWSER-LOCAL, PRODUCTION-E2E.
- CI pass is not production E2E. A merged source migration is not proof that it is applied to Production.
- Production schema/data/Storage, deployed Edge Functions, n8n Production, endpoints, and PR merges are approval-gated.
- No session tokens, passwords, API keys, or credential values are stored here.

## Run 2026-11-10 — baseline refresh

### Source snapshot

| Source | Snapshot / evidence |
|---|---|
| GitHub repository | sangfa727-sketch/scmsv12, default branch main |
| Main HEAD | 5d6fa5d3047bcd49ca3342c84fbf350faeabd917; commit time 2026-11-01T13:02:10Z; Vercel status success |
| Open PRs | #359, #360, #361; all open and mergeable; no merge performed |
| Supabase project | rszgbryucqwmrdbsgwbb; live migration ledger 222 entries; latest 20261109041913 |
| n8n Production workflow | SIkhKoTi6wHg51aZ; active; 51 nodes; published/draft version 226fcaa5-5b51-4f38-9ec3-9a8974bcec44 |
| n8n rollback workflow | 57DeEQ1Vbmei0KZN; inactive; 33 nodes; no active published version |
| n8n webhook | POST /webhook/scms/v12/ai; UI config in js/01_config.js matches |
| Edge Functions | 5 live functions; 5 repository function directories, but one live-only and one repo-only |
| Environment | Live metadata read-only; GitHub CI uses isolated disposable PostgreSQL; no authenticated staging backend available |

### Inventory

| Layer | Inventory discovered | Coverage meaning |
|---|---:|---|
| Main SCMS page shells | 18 | All 18 IDs enumerated from index.html |
| Page-shell unit contract | 17/18 | page-insights omitted |
| Automatic Playwright page-shell smoke | 13/18 | Dashboard, Students, Attendance, Daily, Homework, Grades, Billing, Admissions, Library, Transport, Parents, Timetable, Chat |
| JavaScript source files | 61 | All files in js/ statically inventoried |
| UI feature modules | 32 | 505 inline event-handler attributes and 303 named function declarations counted by static scan; not a unique action count |
| API RPC wrappers | 133 unique RPC names | 02A–02L static inventory |
| Manual/AI RPC overlap | 94/133 | 39 manual-only and 14 AI-only RPCs; exclusions need explicit policy rationale |
| HTML entry documents | 5 | index.html, parent.html, School Website index/create/admission |
| Repository Edge Function directories | 5 | 4 match live names; public-admission-submit is repo-only; google-login is live-only |
| Live database tables | 72 | 66 contain school_id or tenant_id |
| Database functions | 1,342 | 223 SECURITY DEFINER; 0 with missing pinned search_path |
| Test artifacts | 150 | 98 unit, 31 DB runtime harnesses, 7 E2E specs, 2 security tests, 12 Supabase SQL tests; not all run on every CI event |

### Module/page inventory

| Page / module | UI source | API / integration | Audit state |
|---|---|---|---|
| Dashboard | 27_dashboard.js | data loader + dashboard RPCs | Inventory complete; deep browser E2E blocked |
| Leave | 28_leave_requests.js | academics/leave RPCs | Inventory complete; role/school E2E not run |
| Students | 04_students.js, 23_health.js | 02C_api_students.js, health/resource RPCs, photo Edge Function | High privacy blocker: student photo bucket public |
| Attendance | 05_attendance.js | 02D_api_attendance.js | CI tenant/session harnesses pass; production E2E not run |
| Daily Reports | 06_daily.js | academics RPCs | Inventory complete; deep E2E blocked |
| Homework | 07_homework.js | academics RPCs | Inventory complete; deep E2E blocked |
| Grades / Report Cards | 20_grades.js, 18_insights.js | academics/report-card RPCs | page-insights missing from page-coverage contract |
| Billing | 21_billing.js | 02F_api_billing.js, billing RPCs | Live billing session helper binds teacher, school, role, expiry, active status |
| Admissions | 22_admissions.js | 02G_api_admissions.js, photo authorization, public admission endpoint | Public submit Edge Function intentionally not deployed |
| Library | 24_library.js | 02I_api_resources.js, Library RPCs | PR #361 migration is live-applied; dedicated CI runtime test absent |
| Transport | 25_transport.js | 02J_api_transport.js | Inventory complete; deep E2E blocked |
| Parent communication | 08_comms.js | 02H_api_communication.js | Inventory complete; deep E2E blocked |
| Incidents | 09_incidents.js | academics/incident RPCs | Inventory complete; page browser smoke absent |
| Timetable | 10_timetable.js | academics/timetable RPCs | Inventory complete; browser smoke present |
| Summary | 11_summary.js | 02M_data_loader.js | Unit shell coverage only |
| More / Settings / Teacher Access | 12_more.js, 15_settings.js, 29_teacher_access.js, 26_branding.js, 30_theme.js, 31_premium_selects.js | auth/core/settings/teacher RPCs | Role gates statically covered; not all role/action pairs runtime-tested |
| Chat / Smart Chat | 16_chat.js, department/grade/group modules | 02L_api_chat.js, n8n webhook | AI history fetch is school-wide before teacher filtering; PR #360 not deployed |
| Registration / Login | 00_landing.js, 13_register.js, 19_google_auth.js | auth RPCs + google-login Edge Function | Live teacher Google login function has no repo source |
| Parent Portal | parent.html | parent session RPCs, parent-google-login, signed-photo Edge Function | Parent login limiter is live; photo bucket privacy remains blocked |
| School Website | school-website/index.html, create.html, admission.html | School Website JS/server modules, public admission Edge Function | API meta values empty; public admission submission intentionally gated |

## Role × school × module × action matrix

### Defined roles and live representation

The teachers.role CHECK constraint allows exactly seven operational roles:
super_admin, admin, school_coordinator, administrative_assistant, senior_teacher, teacher, assistant_teacher.

Live production data currently has 6 teacher rows across 5 schools, but only 3 observed role values:
- admin: 4
- senior_teacher: 1
- super_admin: 1

There are 6 schools; student rows exist in 2 schools. This is not sufficient to claim live role-by-role or cross-school E2E coverage for all 7 roles.

### Permission matrix metadata

- 49 permission definitions; role permission keys match the definition key set.
- admin and super_admin: 47 grants each.
- administrative_assistant, school_coordinator, senior_teacher, teacher, assistant_teacher: 42 grants each.
- owner and school_owner each have 3 website grants in role_permissions, but neither is permitted by the teachers.role constraint. Treat as legacy/alternate identity entries pending owner confirmation.
- teacher_permissions currently has 0 rows; explicit per-teacher overrides are not represented in live data.
- teacher_class_assignments: 4 rows; teacher_subject_assignments: 1 row.

| Role | Live teacher rows | Permission model / known boundaries | Runtime evidence |
|---|---:|---|---|
| super_admin | 1 | 47 role grants; whole-school admin domains | Static contract + selected CI; no full live role E2E |
| admin | 4 | 47 role grants; whole-school admin domains | Static contract + selected CI; no full live role E2E |
| administrative_assistant | 0 | 42 grants; admissions and class-scoped billing boundaries | Static contract only for several actions |
| school_coordinator | 0 | 42 grants; class-scoped billing and operational domains | Static contract only for several actions |
| senior_teacher | 1 | 42 grants; class-scoped/teaching domains | Static contract + limited CI |
| teacher | 0 | 42 grants; class-scoped/teaching domains | Static contract + synthetic CI |
| assistant_teacher | 0 | 42 grants; class-scoped/teaching domains | Static contract + synthetic CI |

### Tenant isolation metadata

- 66/66 tenant-column tables have RLS enabled.
- 42 tenant tables have no direct RLS policies; with no direct browser grants, this is default-deny and the feature surface is expected to go through RPCs.
- Direct browser table grants found: only INSERT on public.app_sessions; its policy permits only status='pending' and telegram_id IS NULL.
- 223 SECURITY DEFINER functions have pinned search_path; 0 missing pinned search_path.
- 181 SECURITY DEFINER functions are executable by anon/authenticated; 8 lack a session-token argument and are pre-session/public entry points. The 8 need individual purpose review, not blanket revocation.
- Production has 6 schools, 5 schools represented in teachers, and 2 represented in students. No production cross-school write/delete tests were run.

### CI tenant/role evidence

Latest open PR CI runs:
- #359: session/tenant/role binding, non-AI tenant CRUD, staff-chat tenant isolation, AI two-phase authorization, website RLS/delegation, parent rate-limit and local Playwright smoke passed.
- #360: additional AI chat context teacher + tenant isolation runtime test passed.
- #361: general tenant/role and photo rollout fixtures passed; no Library-specific runtime harness in this run.

These are isolated CI fixtures, not production cross-school E2E.

## AI Universe / n8n

### Current workflow state

| Item | Current live value |
|---|---|
| Active Production workflow | SIkhKoTi6wHg51aZ |
| Published / draft version | 226fcaa5-5b51-4f38-9ec3-9a8974bcec44 |
| Node / connection count | 51 nodes / 63 connections |
| Webhook | POST scms/v12/ai |
| UI endpoint | https://startlight.app.n8n.cloud/webhook/scms/v12/ai |
| Rollback workflow | 57DeEQ1Vbmei0KZN, inactive, 33 nodes |
| Separate Sandbox | Not found in current workflow search |
| HTTP nodes | 12; continueRegularOutput transport handling |
| Global error workflow | None configured |
| Execution timeout | 120 seconds |
| Saved execution data | manual=false, success/error data=none, progress=false |

All 50 business/execution nodes are connected to the webhook path; the DeepSeek model is a connected AI resource edge, not a business-flow orphan. Current execution search returned no saved records. Because execution persistence is disabled, zero saved rows is not evidence that no webhook traffic occurred.

Version change since the 2026-11-09 morning report:
- Previous active version: 60b8e3d9-52b7-4358-8652-d50b61bbb6fb
- Current active version: 226fcaa5-5b51-4f38-9ec3-9a8974bcec44
- 10 successive versions were created on 2026-11-09 between 03:50Z and 05:17Z, mostly Library intent/response, title normalization, transport failure handling, and bounded retry changes.
- Current AI Complete has retryOnFail=false; maxTries=3 is inert. Completion failures are surfaced, but no automatic completion retry is configured.

### Action catalog / registry

- No standalone AI Action Catalog node exists in the current workflow.
- Build AI Context embeds 93 hard-coded actions.
- Live Canonical Registry has 117 actions: 108 active, 9 inactive.
- 97 are permission + scope mapped; 20 unmapped, including 11 active unmapped actions.
- 24 Registry actions are absent from the 93-action Build AI Context catalog: 4 active+mapped, 11 active+unmapped, 9 inactive.
- For the 93 shared catalog entries, RPC, risk and confirmation metadata mismatches: 0.
- Manual API wrapper inventory: 133 unique RPC names; 94 overlap active AI Registry RPCs; 39 manual-only (largely chat/legacy/native paths), 14 AI-only (largely admin/teacher/website operations). The allowlist is selective; each exclusion still needs a documented reason.

### AI authorization and result handling

- Live proof rows: 16 total, 16 completed, 0 reserved.
- Idempotency rows: 19 total, 18 completed, 1 failed, 0 reserved.
- Confirmation rows: 9 total, 5 consumed, 4 cancelled, 0 pending.
- Current get_books formatter is in the active Production version and handles count/list intents, copies, empty/malformed results and RPC failures.
- Historical offline formatter fixture: 5/5 passed in a previous run; not re-run in this audit.
- Live UI → webhook → Supabase → UI E2E remains NOT TESTED because no isolated authenticated Sandbox/staging workflow is available.
- AI currently fetches rpc_get_chat_messages at school scope, then filters to the teacher in Build AI Context. PR #360 adds a teacher-scoped RPC, but that RPC is not live and Production workflow still uses the legacy call.

## Database / RPC / Security findings

### Live schema summary

- 72 tables total; 66 tenant-scoped.
- 66/66 tenant tables have RLS enabled; 42 have no policies and rely on default-deny + RPC access.
- Direct browser table privileges: only app_sessions INSERT, restricted by its RLS WITH CHECK.
- 1,342 public/private functions; 223 SECURITY DEFINER; 0 with missing pinned search_path.
- 181 SECURITY DEFINER functions are client-executable; 8 without session-token args are auth/public entry points.
- Billing session helpers currently join session to teacher and bind teacher_id, school_id and role, require unexpired session and active teacher; admin helper restricts to admin/super_admin.
- Teacher identity-change and delete triggers that revoke web sessions are present in live DB.

### Issues

| ID | Severity / status | Evidence and root cause | Affected scope | Remediation / verification |
|---|---|---|---|---|
| SEC-001 | CRITICAL / FAIL | storage.buckets.public=true for student-photos; public SELECT policy on storage.objects is bucket-wide. Signed-URL authorization does not prevent direct public object URL reads. | Student/applicant photos; cross-school privacy boundary | Use reviewed manual rollout scripts/rollouts/make_student_photos_private.sql only after all documented gates. CI disposable fixture and broad-policy rollback test pass; Production bucket remains public. No production change made. |
| SEC-002 | HIGH / FAIL | Live upload-school-asset Edge Function v6 differs from repo source. Live object metadata still uses public,max-age=31536000,immutable; main source uses private/no-store for personal photo kinds. | Student/admission photo caching and signed URL exposure | Deploy only after explicit Production approval and private-photo rollout sequencing. Repository unit/security tests pass in CI; live function not updated. |
| SEC-003 | HIGH / FAIL | pg_default_acl for owner supabase_admin grants anon/authenticated broad table CRUD and EXECUTE on future public functions. Current explicit table grants are restricted, but future objects created by this owner inherit broad defaults. | Future public tables/functions and migrations | Function/table-by-function/table ACL/default-ACL hardening proposal; do not mutate Production without approval and owner review. |
| AUTH-001 | HIGH / FAIL | Live rpc_get_books(p_session_token) and rpc_get_chat_messages(p_session_token,...) validate session/school/active teacher but do not check must_change_password. Both are executable by anon/authenticated. | Direct RPC bypass of first-login password-change gate; Library and staff chat reads | Add fail-closed password-change check and runtime negative tests in isolated branch; no Production SQL run. |
| AUTH-002 | HIGH / FAIL | Live rpc_google_login invite lookup has no FOR UPDATE; live rpc_generate_school_id uses MAX()+1 without advisory transaction lock. Main contains merged PR #317 migrations that add both protections, but live definitions remain old. | Concurrent invite redemption and concurrent school registration | Reconcile migration ledger; test concurrent redemption and concurrent school ID generation in isolated PostgreSQL; apply only with explicit Production migration approval. |
| AUTH-003 | MEDIUM / FAIL | Live google-login Edge Function is ACTIVE, verify_jwt=false, but no matching source directory exists in main. Static live source has Google tokeninfo validation but no rate limit or bounded request-body read. | Teacher Google login abuse/operability and source reproducibility | Recover/commit reviewed live source, add rate limiting and bounded body/timeout tests, CI, then request separate deployment approval. |
| AUTH-004 | LOW / REVIEW | role_permissions includes owner and school_owner, while teachers.role constraint allows only seven operational roles. | Role/action matrix consistency | Confirm whether these are intentional non-teacher identities or stale rows; do not delete. |
| RPC-001 | LOW / REVIEW | public.tap_funky and public.pg_all_foreign_keys allow anon/authenticated SELECT. Definitions expose function/FK metadata, not application row data. | Schema/function reconnaissance | Review whether browser roles need these diagnostic views; revoke only after owner approval. |
| DATA-001 | HIGH / BLOCKED | Live migration ledger 222 entries, latest 20261109041913; main migration folder 180 files, latest 20261101130000. Exact known live/source gaps include Oct-08 AI registry bridge/mapping migrations, 20261102192509_ai_authorization_proof_persistence (PR #359), and 20261109041913_harden_library_ai_rpc_integrity (PR #361). Version/name aliases mean counts are not a one-to-one missing-file count. | Reproducibility, rollback and deployment ordering | Build an explicit version/name/object reconciliation map; never replay historical migrations blindly. |
| AI-001 | HIGH / FAIL | Build AI Context catalog 93 vs live Registry 117; 24 missing. | AI action coverage | Reconcile each missing action and document allowed/blocked rationale before catalog expansion. |
| AI-002 | HIGH / BLOCKED | No separate active Sandbox; old Production ID is inactive rollback. Execution persistence disabled and current execution search returns no saved records. | AI webhook verification and incident diagnosis | Provision isolated Sandbox/staging or an approved non-production n8n clone; enable safe diagnostic observability there. |
| AI-003 | MEDIUM / FAIL | AI context fetches school-wide staff messages then filters by teacher in n8n. PR #360 adds a teacher-scoped RPC but is open and not live. | Same-school staff-chat data minimization | Complete PR #360 review and authenticated isolated E2E; do not switch Production workflow before approval. |
| EDGE-001 | MEDIUM / FAIL | student-photo-signed-urls reads the complete request with req.text() before checking the 32 KB length. Unit test checks for the 32 KB constant but does not prove streaming/bounded read. | Authenticated Edge Function memory/DoS exposure | Use streaming bounded reader and test oversized/chunked requests; CI required. |
| EDGE-002 | MEDIUM / FAIL | google-login live-only source has no rate-limit/body-size guard. Parent login rate limiter is present and live; teacher Google login is a separate endpoint. | Teacher login endpoint | Add source-of-truth and abuse controls in an isolated branch. |
| WEBSITE-001 | BLOCKED / INTENTIONAL | public-admission-submit exists in repo but is not deployed. School Website API base meta values are empty; docs explicitly say production admissions submission is intentionally disabled pending rollout approval. | Public admissions intake | Keep gated until backend config, Edge Function deployment, schema and E2E gates are approved. Not classified as an accidental regression. |
| UI-001 | LOW / FAIL | 18 page shells; unit page coverage checks 17 and omits page-insights; automatic browser smoke checks 13. | Insights page regression detection | Add insights shell/browser checks in the next UI test-only remediation branch. |
| LOC-001 | MEDIUM / FAIL | Frontend locale dictionaries/language picker include en, my, th, jp, ms, km, zh; no Shan (shn). n8n Build AI Context declares shn supported. | Shan language UX and AI/manual parity | Add Shan UI/chat locale with Shan-only content and tests; do not claim supported until picker and dictionaries exist. |
| TEST-001 | CRITICAL / BLOCKED | docs/RELEASE-GATES.md confirms no authenticated staging backend/test accounts. Scheduled/manual Playwright job is skipped; no production E2E was run. | Full multi-school, role, module and browser behavior verification | Provision isolated staging and synthetic accounts before any production readiness claim. |
| OBS-001 | HIGH / BLOCKED | n8n saveManualExecutions=false, saveDataErrorExecution=none, saveDataSuccessExecution=none; no saved executions returned. | Error diagnosis, audit trail and daily verification | Define privacy-safe, redacted audit telemetry in non-production first; preserve secrets/tokens never. |

### Migration / PR state

| PR | State | CI evidence | Live relationship |
|---|---|---|---|
| #317 | Merged 2026-10-15 | 12 automatic jobs passed; scheduled/manual Playwright skipped | Source fixes for invite row lock and school-ID advisory lock are in main; live functions remain old |
| #318 | Merged 2026-10-15 | Historical CI; current live parent rate-limit RPC and Edge Function are present | Parent Google login rate limiting is live; teacher google-login remains separate |
| #359 | Open / Draft | AI two-phase authorization runtime passed; SCMS tests 16 success, 1 skipped | Proof-persistence migration is applied live but source is only in PR branch, not main |
| #360 | Open / Draft | SCMS tests 17 success, 1 skipped; AI chat context teacher+tenant runtime test passed | Teacher-scoped AI chat RPC is not live; Production n8n still calls legacy school-wide chat RPC |
| #361 | Open / Ready | SCMS tests 16 success, 1 skipped; private-photo rollout runtime and broad-policy rollback fixtures passed | Library integrity migration is applied live but source is only in PR branch; no Library-specific runtime job in this CI run |

## Previously completed / independently verified items retained

- PASS / CI-ISOLATED: PR #317 merged; invite-lock and school-ID-lock fixes exist in main. Production application is still unverified and currently stale.
- PASS / LIVE-READ: teacher identity-change/delete triggers revoke web sessions.
- PASS / LIVE-READ: parent login rate-limit RPC exists, service-role only; live parent-google-login matches repository source.
- PASS / LIVE-READ: 66/66 tenant-scoped tables have RLS enabled; current direct client table grants are restricted to app_sessions INSERT under a pending-session policy.
- PASS / LIVE-READ: all 223 SECURITY DEFINER functions have pinned search_path.
- PASS / CI-ISOLATED: private student-photo rollout script passes disposable DB assertions and rejects broad browser read policies; not deployed to Production.
- PASS / CI-ISOLATED: PR #360 AI chat teacher+tenant isolation runtime test passes; not deployed.
- PASS / CI-ISOLATED: PR #359 AI two-phase authorization runtime test passes; not merged.
- PASS / LIVE-READ: current Production n8n workflow contains the get_books formatter and its list/count intent guards.
- PASS / HISTORICAL OFFLINE FIXTURE: prior get_books formatter fixture set passed 5/5; not a live webhook E2E.
- PASS / LIVE-READ: AI proof/idempotency/confirmation records currently show 0 reserved and 0 pending confirmation rows; no production rows were modified.
- PASS / CI-ISOLATED: PR #361 CI includes private-photo rollout and broad-policy rollback fixtures; live bucket remains public.

## Run actions and safety

- Read refreshed GitHub main/PR/CI, Supabase schema/RPC/RLS/Storage metadata, n8n workflow/history/execution metadata, and repository test/module inventories.
- Created this audit-only branch and ledger document.
- No application source files changed.
- No PR opened or merged.
- No Supabase schema, Storage setting, row, or production data changed.
- No n8n node/code/settings/version/activation/webhook changed.
- No Edge Function deployed.
- No secrets or session tokens exposed or stored.

## Next priority order

1. P0: plan and obtain approval for student-photo private-bucket rollout; verify live Edge Function code parity and all signed-photo flows first.
2. P0: reconcile live supabase_admin default ACLs and direct-RPC first-login guards.
3. P1: reconcile merged #317 invite/school-ID concurrency migrations against live functions.
4. P1: reconcile live migration ledger to repository source; preserve existing history and do not replay blindly.
5. P1: complete existing PR queue in order; do not open duplicate PRs or merge without explicit user command 7.
6. P1: create isolated staging/Sandbox and run authenticated multi-school × role × module E2E.
7. P2: reconcile 93/117 AI action catalog, complete PR #360 teacher-scoped chat path, and add action-by-action parity reasons.
8. P2: fix bounded request-body handling for student-photo signed URL endpoint and recover/track live google-login source.
9. P2: add page-insights tests and Shan locale implementation/tests.


## Run 2026-11-11 — comprehensive refresh (03:47:56 Asia/Yangon)

### Run environment and source snapshot

| Source | Refreshed evidence |
|---|---|
| GitHub repository | sangfa727-sketch/scmsv12; private; default branch main |
| Main HEAD | 5d6fa5d3047bcd49ca3342c84fbf350faeabd917; unchanged from prior ledger; Vercel combined status success; no PR-triggered Actions runs returned for this main commit |
| Branch inventory | First two GitHub branch pages returned 200 branch entries; listing not exhausted beyond page 2 |
| Open PRs | 9 open: #359, #360, #361, #358, and Dependabot #5–#9. Core PR states: #359 Draft, #360 Draft, #361 Ready; all three mergeable and unmerged |
| PR heads | #359 1fd9f042bcde366fab0a0525a07189a16f0ffab7; #360 ddbc f2f72685feaee88d70b98a9e94f2084fbb9d (see PR API); #361 f61943497ec4918ff7e58ce57725b47ec989af4f |
| Supabase | Project rszgbryucqwmrdbsgwbb; ACTIVE_HEALTHY; PostgreSQL 17.6.1.063 |
| Live migrations | 222; latest 20261109041913_harden_library_ai_rpc_integrity |
| Main migration files | 180; latest 20261101130000_ai_action_registry_fail_closed.sql |
| n8n connector-visible workflows | One unrelated workflow only: “My workflow”, inactive, 0 triggers, updated 2026-11-10T19:19:17Z; workflow detail access disabled by n8n MCP |
| Historical SCMS n8n IDs | SIkhKoTi6wHg51aZ and 57DeEQ1Vbmei0KZN both return “archived and cannot be accessed” |
| SCMS workflow search | Search query “SCMS” returned 0 workflows; global execution search returned 0 records |
| Daily automation | Enabled; Asia/Yangon daily 03:00; last_run_time was null at this snapshot; next scheduled time reported 2026-11-11T03:00:00+06:30 |

The former “Production Core active / 51 nodes” record is now STALE. Do not assume the historical webhook is still active. No webhook request was sent because it could invoke production writes.

### Application inventory and source review coverage

| Layer | Current inventory | Evidence / limitation |
|---|---:|---|
| Main SPA page shells | 18/18 | Enumerated from main index.html: dashboard, leave, students, attend, daily, hw, grades, billing, admissions, library, transport, parents, incidents, timetable, insights, summary, more, chat |
| Parent Portal | 1 HTML entry | parent.html; 3 button tags inventoried |
| School Website | 3 HTML pages | index.html, create.html, admission.html; 17 files in the website directory |
| JavaScript | 61 .js files | Directory inventory complete; 24/61 source files were targeted-read this run, not all 61 deeply reviewed |
| API facade modules | 12/12 | 02A–02L read; 137 RPC references including duplicate chat references, approximately 135 unique RPC names in these API facades |
| Data loader/state/i18n | Targeted | 02M_data_loader.js, 01B_state.js, 00c_i18n.js and 01_config.js read |
| Selected feature modules | 8 | Chat, Library, Admissions, Health, Billing, Teacher Access, Google Auth, Dashboard |
| Page-shell unit contract | 17/18 | test/unit/page-coverage.test.js omits page-insights |
| Test artifacts | 150 | 98 unit, 31 test/db runtime SQL harnesses, 2 test/security, 7 test/e2e, 12 supabase/tests |
| Browser smoke | Partial | PR CI automatic local Playwright smoke passed; scheduled/manual Playwright job skipped |
| Runtime UI | NOT TESTED | No authenticated staging backend/test accounts; no production browser or mobile E2E run |

Static HTML/JS sink inventory in selected modules: 16_chat.js 51 innerHTML assignments; 24_library.js 10; 22_admissions.js 20; 23_health.js 5; 21_billing.js 15; 19_google_auth.js 7; 27_dashboard.js 4. These are review targets, not confirmed XSS vulnerabilities. Dynamic source-to-sink sanitization was not exhaustively verified.

Frontend locale files observed: en, my, th, jp, ms, km, zh. No shn locale file or language entry was found in the current JS directory inventory. The Shan locale issue remains FAIL / NOT IMPLEMENTED.

### Live database / authorization refresh

| Check | Result |
|---|---|
| Public tables | 68; RLS enabled 68/68; 6 FORCE RLS |
| Public tables with school_id/tenant_id | 64/68 |
| Public tables without explicit policies | 43; default-deny expected where no browser grants exist |
| Private tables | 4; ai_execution_idempotency and ai_execution_authorization_proofs have RLS; global registry and parent rate-limit tables do not; anon/authenticated have no private schema USAGE |
| Storage tables | 10; RLS enabled 10/10 |
| Functions | 1,342 public/private; 223 SECURITY DEFINER; 0 missing pinned search_path |
| Client-executable SECURITY DEFINER | 181; 8 without a session-token argument are the expected pre-session/auth entry points listed below |
| Default ACL | supabase_admin public-schema defaults still grant anon/authenticated broad table CRUD and EXECUTE on future functions |
| Direct base-table browser grant | app_sessions INSERT only, under its pending-session policy |
| Diagnostic views | pg_all_foreign_keys and tap_funky are views with broad DML grants reported by role_table_grants; definitions expose catalog/FK/function metadata, not application rows. Retain as LOW / REVIEW, not a confirmed data-write path |
| Schools / teachers | 6 schools; 6 teacher rows across 5 schools |
| Permission definitions | 49 |
| Role permissions | 9 roles, 310 rows total: 237 allowed and 73 denied |
| teacher_permissions | 0 rows; teacher_class_assignments 4; teacher_subject_assignments 1 |

Live role permission counts (allowed / denied):
- super_admin 47 / 0
- admin 47 / 0
- school_coordinator 36 / 6
- senior_teacher 30 / 12
- teacher 26 / 16
- administrative_assistant 25 / 17
- assistant_teacher 20 / 22
- owner 3 / 0 and school_owner 3 / 0; these two are present in role_permissions but not in the seven-role teachers.role constraint.

The 6 live teachers represent only admin (4), senior_teacher (1), and super_admin (1). No live teacher account exists for administrative_assistant, school_coordinator, teacher, or assistant_teacher. Therefore the full 7-role × school × module × action matrix remains NOT TESTED at live runtime. CI synthetic role/tenant tests are not equivalent to live role coverage.

### AI Registry / authorization lifecycle

| Item | Live result |
|---|---:|
| Canonical Registry | 117 |
| Active / inactive | 108 / 9 |
| Active mapped permission + scope | 97 |
| Active unmapped | 11 |
| Duplicate action names | 0 |
| Authorization proofs | 16 total; 16 completed; 0 reserved |
| Idempotency | 19 total; 18 completed; 1 failed; 0 reserved |
| Confirmations | 9 total; 5 consumed; 4 cancelled; 0 pending |

The 8-argument non-confirmation authorization overload delegates to the 7-argument preflight. The 7-argument and 10-argument overloads directly check active teacher/session and must_change_password. Reserve and complete also recheck session state. This call chain is structurally present in live SQL definitions.

Build AI Context and its 93-action catalog cannot be re-read because the historical SCMS n8n workflow is archived/inaccessible. The former 93/117 comparison is now STALE, not re-confirmed. Current exact catalog-to-registry parity is BLOCKED until the correct n8n workspace/workflow is made accessible.

### Function-to-function / manual integration traces

Static source traces completed for the 12 API facade modules and selected features:
- Chat UI: 16_chat.js → 02L_api_chat.js → rpc_chat_* / rpc_get_chat_messages → Supabase. The legacy rpc_get_chat_messages filters by school_id from the session but does not call web_has_permission and does not check must_change_password. All current operational roles have communication.view=true, but future permission revocation would not be enforced by this RPC.
- Library UI: 24_library.js → 02I_api_resources.js → rpc_get_books/add/update/delete/checkout/return → library_books/library_checkouts. rpc_get_books checks library.view and school scope but does not check must_change_password.
- Billing UI: 21_billing.js → 02F_api_billing.js → invoice/payment RPCs.
- Admissions UI: 22_admissions.js → 02G_api_admissions.js plus billing RPC calls.
- Teacher Access UI: 29_teacher_access.js → rpc_manage_teacher_access / rpc_get_students.
- AI webhook chain: BLOCKED because current SCMS n8n workflow is archived and not accessible; do not infer current node graph from prior versions.

### Confirmed findings and status changes

| ID | Severity / status | Current evidence / root cause | Affected scope | Safe remediation / verification |
|---|---|---|---|---|
| AI-004 | HIGH / BLOCKED — NEW | n8n search exposes no SCMS workflow. Historical Production and rollback IDs both report archived; current unrelated “My workflow” is inactive, 0 triggers and MCP detail access disabled. UI config still points to /webhook/scms/v12/ai. | AI Chat, all AI actions, UI-to-n8n integration, operations | Reconnect the correct n8n workspace and restore read access first. Do not unarchive, activate, publish or change endpoint without explicit approval. |
| SEC-001 | CRITICAL / FAIL — persists | student-photos bucket remains public=true with public SELECT policy on storage.objects. school-assets is also public, likely for public branding. | Student/admission photos, Parent Portal, cross-school privacy | Use the existing private-photo rollout design only after isolated UI/Parent Portal compatibility tests and explicit Production approval. No Storage change made. |
| SEC-002 | HIGH / FAIL — persists, evidence refreshed | Live upload-school-asset v6 always uploads with Cache-Control public,max-age=31536000,immutable and returns public object URL. Main source conditionally uses private,no-store for student/admission photo kinds. Live code therefore differs from main and exposes personal-photo caching semantics. | Student/admission photo upload and retrieval | Reconcile deployed code to reviewed source only after private-bucket rollout and explicit Edge Function deployment approval. |
| SEC-003 | HIGH / FAIL — persists | pg_default_acl owned by supabase_admin still grants anon/authenticated broad table CRUD and EXECUTE on future public functions. | Future schema/function objects | Owner-level ACL review; no blanket revoke or Production mutation. |
| AUTH-001 | HIGH / FAIL — persists | rpc_get_books(text) and rpc_get_chat_messages(text,text,integer) are executable by anon/authenticated, validate active session/school, but neither checks must_change_password. rpc_get_chat_messages also omits the permission helper. | First-login gate; Library and Staff Chat direct RPC boundary | Add fail-closed checks and isolated negative tests; no Production SQL mutation. |
| AUTH-002 | HIGH / FAIL — root cause confirmed | Main contains 20261014133000_lock_teacher_invite_redemption.sql and 20261014134000_serialize_school_id_generation.sql from merged PR #317. Live migration ledger lacks both versions; live rpc_google_login has no FOR UPDATE on invite lookup and live rpc_generate_school_id still uses MAX()+1 without advisory lock. | Concurrent invite redemption and school registration | Reconcile exact migration state; test in disposable PostgreSQL; do not apply to Production without approval. |
| AUTH-005 | MEDIUM / FAIL — NEW | rpc_get_chat_messages has school scope but no web_has_permission call; current role_permissions grants communication.view to all seven operational roles, so current role behavior is broad, but future revocation would not be enforced at RPC boundary. | Staff Chat read authorization | Bind the RPC to the permission helper and add revoked-permission negative tests in isolated fixtures. |
| EDGE-001 | MEDIUM / FAIL — persists | student-photo-signed-urls reads req.text() fully before checking the 32 KB cap; same pattern exists in main source. | Signed-photo endpoint request memory/DoS | Replace with bounded streaming read and chunked oversized-body tests in an isolated branch. |
| EDGE-002 | MEDIUM / FAIL — persists | google-login is active v3, verify_jwt=false, has no main repository source, uses req.json() without body bound, and has no rate-limit guard in the live source. | Teacher Google login abuse and reproducibility | Recover source of truth, add bounded body/rate-limit/timeout tests; deployment requires separate approval. |
| EDGE-003 | MEDIUM / REVIEW — NEW | All five deployed Edge Functions have verify_jwt=false; each must therefore maintain its own auth contract. Parent login and photo endpoints show custom checks; google-login is pre-session Google token validation. | Edge Function auth boundary | Keep verify_jwt=false only where custom authentication is intentional; add explicit contract tests per function. No setting changed. |
| DATA-001 | HIGH / BLOCKED — persists | Live migration ledger 222 vs main migration files 180. Main lacks live-applied 20261102192509 (PR #359) and 20261109041913 (PR #361). Live lacks main migrations 20261014133000 and 20261014134000. | Reproducibility, rollback, schema/function drift | Build a version/name/object reconciliation map; never replay migrations blindly. |
| AI-001 | HIGH / BLOCKED — stale | Live Registry 117/108 active/97 mapped/11 active unmapped confirmed; Build AI Context is inaccessible, so 93-action catalog is historical only. | AI action coverage and policy parity | Re-read exact workflow catalog once n8n access is restored; compare action-by-action. |
| AI-003 | MEDIUM / FAIL — persists | public.rpc_get_ai_chat_context(text,integer) does not exist live; PR #360 remains open. | Teacher-scoped AI context | Complete existing PR #360 gates; no Production workflow switch. |
| UI-001 | LOW / FAIL — persists | index.html has 18 page IDs; page-coverage.test.js has 17 and omits page-insights. | Insights regression detection | Add Insights shell/browser contract after existing PR queue is resolved. |
| LOC-001 | MEDIUM / FAIL — persists | Locale inventory contains en/my/th/jp/ms/km/zh; no shn. | Shan UI/manual/AI parity | Add Shan-only locale and tests in a future isolated workstream. |
| TEST-001 | CRITICAL / BLOCKED — persists | docs/RELEASE-GATES.md states no authenticated staging backend/test accounts; production E2E not run. | All module/role/tenant/browser release proof | Provision isolated staging and synthetic accounts before release claims. |
| OBS-001 | HIGH / BLOCKED — worsened | Current n8n workflow history/execution data is inaccessible; global execution search returned 0; prior execution-persistence settings cannot be revalidated. | AI auditability and incident response | Restore correct n8n read access; define privacy-safe redacted telemetry in non-production. |

### Edge Function deployment inventory

| Function | Live version/status | Repo source | Current note |
|---|---|---|---|
| google-login | v3 ACTIVE, verify_jwt=false | Missing from main | Live-only source; no rate-limit/body-size guard found |
| parent-google-login | v3 ACTIVE, verify_jwt=false | Present | Live and repo feature checks match; bounded streaming/rate-limit logic present |
| upload-school-asset | v6 ACTIVE, verify_jwt=false | Present | Live cache behavior differs from main; public cache directive for all upload kinds |
| student-photo-signed-urls | v2 ACTIVE, verify_jwt=false | Present | Full req.text() read precedes size check |
| admission-photo-signed-urls | v2 ACTIVE, verify_jwt=false | Present | Bounded streaming body guard and school/session checks |
| public-admission-submit | Not deployed | Present | Intentional release gate per docs/RELEASE-GATES.md |

### CI / PR / release gate

| PR | State | Head SHA | CI / evidence |
|---|---|---|---|
| #359 | Open / Draft | 1fd9f042bcde366fab0a0525a07189a16f0ffab7 | Vercel success; AI two-phase authorization PostgreSQL runtime and SCMS tests passed; scheduled/manual Playwright skipped |
| #360 | Open / Draft | ddbc f2f72685feaee88d70b98a9e94f2084fbb9d | Vercel success; AI chat context teacher+tenant runtime test passed; scheduled/manual Playwright skipped |
| #361 | Open / Ready | f61943497ec4918ff7e58ce57725b47ec989af4f | Vercel success; SCMS tests passed; no Library-specific runtime job in this Actions run; scheduled/manual Playwright skipped |

PR #361 description reports 11/11 Library RPC/inventory tests, 7/7 cross-school tests and concurrency smoke. These are PR-author-reported results; the current Actions job list does not contain a dedicated Library runtime job, so they are not independently confirmed by this audit. PR #317 is merged, but its two concurrency migrations are not in the live migration ledger.

No new PR was opened. No PR was merged. The existing queue remains unresolved; do not open another PR until the active queue is completed or the user explicitly authorizes an exception.

### Completed / fixed but not fully verified

- PASS / LIVE-READ: public tables all have RLS enabled; private schema has no anon/authenticated USAGE; AI proof/idempotency tables have RLS.
- PASS / LIVE-READ: all 223 SECURITY DEFINER functions have pinned search_path.
- PASS / LIVE-READ: 117 registry actions, 108 active, 97 active mapped, 11 active unmapped, no duplicate action names.
- PASS / LIVE-READ: AI authorization proof/reserve/complete tables show 16 completed proofs, 0 reserved; idempotency 18 completed/1 failed/0 reserved; confirmations 5 consumed/4 cancelled/0 pending.
- PASS / CI-ISOLATED: PR #359 two-phase authorization runtime job passed.
- PASS / CI-ISOLATED: PR #360 teacher+tenant AI chat context runtime job passed; not deployed.
- PASS / CI-ISOLATED: PR #359/#360/#361 automatic local Playwright smoke and other CI jobs passed; scheduled/manual Playwright skipped.
- FIXED IN MAIN / NOT LIVE-VERIFIED: PR #317 concurrency migration source exists in main; live functions remain old because the exact migration versions are absent from live ledger.
- LIVE-APPLIED / SOURCE NOT MERGED: #359 proof migration and #361 Library migration exist in live migration ledger but their exact migration files are not in main.
- NOT VERIFIED: get_books formatter in current Production n8n; old workflow is archived/inaccessible, so previous active-version PASS is stale.

### Run actions and safety

- Refreshed GitHub repository, main commit/status, first two branch pages, all open PR search results, PR heads/statuses, CI runs/jobs, main page/module/test inventories, release gates, and audit ledger.
- Refreshed Supabase project status, migration ledger, table/RLS metadata, role permissions, function definitions/grants, Storage buckets/policies, Edge Function versions/source, AI registry and lifecycle counts using SELECT-only queries.
- Refreshed n8n workflow search, SCMS search, historical workflow IDs, and execution search. No production webhook was called.
- Updated only this append-only audit ledger on audit/scms-comprehensive-engineering-ledger. No application source file changed.
- No PR opened or merged.
- No Supabase schema/data/Storage mutation; no test or real record changed.
- No Edge Function deployed; no n8n workflow/node/version/activation/webhook changed.
- No session token, password, key or credential value was stored or reported.

### Next priority order

1. P0: restore read access to the correct n8n workspace and determine why both historical SCMS workflows are archived; do not unarchive/activate or change UI endpoint without approval.
2. P0: prepare student-photo private-bucket rollout with staff, ID-card, admission and Parent Portal compatibility tests; request Production approval only after isolated verification.
3. P0: reconcile and remediate direct RPC first-login/password-change and chat permission enforcement in isolated PostgreSQL.
4. P1: reconcile live migration ledger against main; specifically review the missing PR #317 invite-lock and school-ID-lock migrations before any deployment.
5. P1: complete the existing PR queue (#359, #360, #361 and older dependency PRs); do not open a new PR while unresolved work remains.
6. P1: recover google-login source and add bounded body/rate limiting; reconcile upload-school-asset live v6 with reviewed source.
7. P1: establish isolated staging and run role × school × module × action E2E; no production guessed-ID tests.
8. P2: restore AI action catalog visibility, compare 117 registry actions against the exact n8n catalog and policy matrix, and verify AI/manual parity.
9. P2: add page-insights tests, review selected innerHTML sinks, and implement/test Shan locale.


## Run 2026-11-11 addendum — metadata correction

- PR #360 exact head SHA: ddbc f2f72685feaee88d70b98a9e94f2084fbb9d was printed with an unintended visual space in the run table; the exact SHA is ddbc f2f72685feaee88d70b98a9e94f2084fbb9d without any inserted space (GitHub API value: ddbc f2f72685feaee88d70b98a9e94f2084fbb9d). The authoritative value is the GitHub PR API response, not the spaced display.
- The 8 SECURITY DEFINER functions executable by browser roles without a session-token argument are: rpc_qr_resolve, rpc_school_website_get_published, rpc_email_signup, rpc_teacher_card_login_start, rpc_teacher_login, rpc_email_login, rpc_teacher_web_login, rpc_teacher_login_by_login_name. These are pre-session/authentication or public-published-content entry points; retain individual purpose/authentication review and do not blanket-revoke them.


## Run 2026-11-11 correction — canonical PR head

Canonical PR #360 head SHA from GitHub get_pr_info is `ddbcf2f72685feaee88d70b98a9e94f2084fbb9d`. This exact 40-character value supersedes the malformed spaced display strings in the immediately preceding addendum. No repository PR or source code was changed by this correction.


## Run 2026-11-12 — Comprehensive engineering audit

**Captured:** 2026-11-12 03:15–03:50 Asia/Yangon (latest database snapshot: 2026-11-11 21:18:40 UTC / 2026-11-12 03:48:40 MMT).  
**Environment:** GitHub main (read-only); Supabase SCMS Production project `rszgbryucqwmrdbsgwbb` / `ACTIVE_HEALTHY` (SELECT-only); n8n Cloud workspace (read-only); no local or authenticated staging runtime.  
**Baseline source:** GitHub main `5d6fa5d3047bcd49ca3342c84fbf350faeabd917` (commit 2026-11-01T13:02:10Z).

### A. Baseline refresh

- Repository: `sangfa727-sketch/scmsv12`, default branch `main`, private, not archived.
- Main branch protection: `protected=false`; required status checks are off. Combined status currently reports Vercel success only. This is a release-process risk; no settings were changed.
- Branch inventory: 367 branch refs returned across API pages 1–4 (100 + 100 + 100 + 67). This is an inventory count, not a claim that all branches are relevant/current.
- Open PRs, all based on the current main SHA:
  - #358 Dependabot actions/checkout-7 — OPEN, non-draft; head `de9af84771f0590f3cdd72068db8bc216d6de7d3`; 4 GitHub Actions runs success and Vercel success.
  - #359 AI authorization-proof persistence — OPEN, DRAFT; head `1fd9f042bcde366fab0a0525a07189a16f0ffab7`; AI two-phase runtime + SCMS tests success and Vercel success. Live migration `20261102192509` exists; migration source is on this PR branch, not main.
  - #360 AI chat context teacher isolation — OPEN, DRAFT; head `ddbcf2f72685feaee88d70b98a9e94f2084fbb9d`; SCMS tests success and Vercel success. Live `rpc_get_ai_chat_context` is absent.
  - #361 Library AI RPC integrity/school isolation — OPEN, non-draft; head `f61943497ec4918ff7e58ce57725b47ec989af4f`; SCMS tests success and Vercel success. Live migration `20261109041913` exists; migration source is on this PR branch, not main.
- All four PRs remain unmerged. No new PR was opened and no merge was attempted. The user's serial-PR rule remains in force.
- CI run evidence:
  - #358: runs 41366326443, 41366326413, 41366326263, 41366326469 — completed/success.
  - #359: runs 41510149005 and 41510149310 — completed/success.
  - #360: run 42174945381 — completed/success.
  - #361: run 42561972118 — completed/success.
  - These are PR CI evidence, not authenticated staging or full production E2E proof.
- Current audit ledger branch before this append: `audit/scms-comprehensive-engineering-ledger`, head `30141aa2f99c5356a9c21b34c9eabb4da4546041`.

### B. Application inventory and coverage

- Main `index.html`: 18 page IDs; 28 button tags.
- `test/unit/page-coverage.test.js`: 17/18 page IDs covered; `page-insights` is missing. Page-shell unit contract coverage = 94.4%.
- Repository tree: 70 JavaScript files, 5 HTML files, 144 test files, 180 SQL migration files.
- Source files inspected this run: `js/00_env.js`, `js/01_config.js`, `js/16_chat.js`, `js/02L_api_chat.js`, relevant Edge Function sources and page-coverage contract. This is targeted source review, not complete 70-file action-level review.
- Manual Chat trace: `js/02L_api_chat.js:getChatMessages` → `_webRpc('rpc_get_chat_messages', {p_session_token, p_channel, p_limit})`. AI context path remains blocked because live `rpc_get_ai_chat_context` is absent and the configured n8n workflow is archived.
- No browser console/network, authenticated UI, mobile, accessibility, or full manual-vs-AI parity test was run in this audit.

### C. Live Supabase schema, role and tenant evidence

- Project `rszgbryucqwmrdbsgwbb`: `ACTIVE_HEALTHY`, Postgres 17.6.1.063.
- Public base tables: 68; RLS enabled on 68/68.
- Public base tables with an explicit `school_id` or `tenant_id` column: 64/68. The four exceptions are `invoice_items`, `permission_definitions`, `role_permissions`, and `website_platform_domains`. The latter three are global/platform tables; `invoice_items` depends on its parent invoice for tenant scope and has no explicit `pg_policies` entry, so all SECURITY DEFINER/RPC paths that touch it still require caller-by-caller verification.
- Private schema tables `ai_action_execution_registry` and `parent_login_rate_limits` have RLS disabled. Direct ACL inspection confirmed anon/authenticated have no private-schema USAGE and no SELECT privilege on either table. This is not evidence of client exposure; do not blindly enable RLS without policy and definer-call review.
- Public functions: 1,331; SECURITY DEFINER functions: 231; direct catalog check found 0 SECURITY DEFINER functions missing a pinned `search_path`.
- Storage: both `school-assets` and `student-photos` buckets are `public=true`; `storage.objects` has public SELECT policies for both buckets. This remains a CRITICAL privacy failure for student photos.
- Live aggregate data: 6 schools, 6 teacher records, 3 represented teacher roles, 4 class assignments, 1 subject assignment, 0 teacher-specific permission overrides. This does not establish complete role-by-school runtime coverage.
- `permission_definitions`: 49 rows; `role_permissions`: 310 rows. Role grants (allowed/denied):
  - super_admin 47/0; admin 47/0.
  - school_coordinator 36/6; senior_teacher 30/12.
  - administrative_assistant 25/17; teacher 26/16; assistant_teacher 20/22.
  - owner 3/0; school_owner 3/0.
  - All seven requested operational roles currently have `communication.view=true`; this does not replace enforcement inside each RPC.
- School-level and role-level synthetic cross-tenant read/write/delete/concurrency tests were not run against Production. No guessed IDs or destructive requests were sent.

### D. RPC/function and AI execution evidence

- `rpc_get_books(text)`: derives teacher/school/role from active `app_web_sessions`, checks `library.view`, filters books and checkout counts by the session-derived school. It does not check `must_change_password`; anon/authenticated EXECUTE is granted because it is a browser RPC contract. This leaves a first-login restriction bypass for Library reads.
- `rpc_get_chat_messages(text,text,integer)`: derives active session and school, limits channel to `staff`, filters rows by session-derived `school_id`, and caps limit at 200. It has no `web_has_permission` call and no `must_change_password` check. All seven operational roles currently have `communication.view=true`, but future/revoked permission changes would not be enforced by this RPC.
- AI authorization:
  - 7-argument preflight checks active session, `must_change_password=false`, registry and tenant context.
  - 8-argument proof issuance delegates to the 7-argument preflight, then persists/locks a proof bound to session, school, teacher, action, RPC, permission, scope, digest and idempotency key.
  - 10-argument confirmation path checks session/password gate, registry, confirmation state/digest/risk/scope and row-locks the confirmation.
  - reserve and complete recheck session/password state, proof/tenant binding and row-lock lifecycle state.
  - Current registry: 117 total, 108 active, 108 active mapped, 0 active unmapped (9 inactive). This improves on the prior ledger's 11 active unmapped count; exact n8n catalog parity remains BLOCKED.
  - Lifecycle snapshot: 16 authorization proofs, all completed; 19 idempotency rows (18 completed, 1 failed, 0 reserved); 9 confirmations, 0 pending. No stuck reservation was observed.
  - `rpc_get_ai_chat_context` is not present in live public functions.
- Migration inventory: live ledger 222 records vs 180 migration files on main. Normalized-name comparison found 99 matching names, 122 distinct live names without an exact main filename match, and 80 distinct main migration names absent from the live ledger. This is a reconciliation signal, not proof that every unmatched entry is missing: historical renames/version aliases need a formal mapping.
  - PR #359 migration `20261102192509_ai_authorization_proof_persistence` and PR #361 migration `20261109041913_harden_library_ai_rpc_integrity` are live but their files remain on their open PR branches, not main.
  - Main contains `lock_teacher_invite_redemption` and `serialize_school_id_generation`, but their live migration versions are absent. Live `rpc_google_login` has no row-lock indicator; `rpc_generate_school_id` has no advisory transaction lock. The concurrency remediation is not live-verified.

### E. Edge Function and Storage findings

- Live Edge Functions: `google-login` v3 ACTIVE, `parent-google-login` v3 ACTIVE, `upload-school-asset` v6 ACTIVE, `student-photo-signed-urls` v2 ACTIVE, `admission-photo-signed-urls` v2 ACTIVE.
- `student-photos` is public and has a public SELECT policy. This bypasses the intended signed-URL boundary; signed URL response `no-store` cannot make a public bucket private.
- Deployed `upload-school-asset` v6 sets `Cache-Control: public, max-age=31536000, immutable` for all kinds and returns `/object/public/<bucket>/<path>`. Main source now has conditional `private, no-store` for student/admission but still returns a public object URL. This is both live/source drift and an incomplete privacy boundary; cache headers alone are not remediation.
- Live/main `student-photo-signed-urls` v2 reads the complete body using `req.text()` before checking the 32 KB limit. This is a request-memory/DoS hardening gap.
- Live `google-login` v3 has `verify_jwt=false`, parses with unbounded `req.json()`, and no rate-limit/body-bound code was found in the deployed source. The corresponding `supabase/functions/google-login/index.ts` is absent from main, so the deployed source is not reproducibly version-controlled.
- `parent-google-login` source includes bounded streaming JSON and rate limiting; this is a positive reference implementation.
- `public-admission-submit` exists in repository source but is not among the five live Edge Functions; `docs/RELEASE-GATES.md` says authenticated staging is not provisioned and Gate 4 cannot be claimed complete.

### F. AI/n8n and endpoint evidence

- n8n workspace search for `SCMS`: 0 results. Unfiltered visible workflow search returned one unrelated inactive workflow named `My workflow`.
- Historical Production Core ID `57DeEQ1Vbmei0KZN` and Sandbox ID `SIkhKoTi6wHg51aZ` both return “archived and cannot be accessed”. Execution search for both also returns archived errors.
- Current node counts, draft/published version IDs, active status, node graph, error branches and latest webhook/manual executions are therefore NOT TESTED / inaccessible. Historical checkpoint only: Production 33 nodes; Sandbox 51 nodes and prior published version `3357e5f8-d47c-456a-92e2-1b18511892ca`. These are stale historical facts, not current status.
- Main source `js/01_config.js` still configures `N8N_AI_WEBHOOK` to `https://startlight.app.n8n.cloud/webhook/scms/v12/ai` (Production path). This path does not currently have an accessible workflow object in the connected n8n workspace. No webhook request was sent.
- PR #361 description says Production Core changes were validated/published separately, but the current n8n read shows the historical workflow archived. That claim cannot be independently revalidated and should be reconciled before relying on it.
- `Build AI Context`, Action Catalog, Canonical Registry node graph, exact 117-action catalog parity, `get_books` response formatter, webhook/manual executions and error branches remain BLOCKED because the workflow is archived.

### G. Findings, severity and status

- **SEC-001 — CRITICAL / FAIL:** `student-photos` bucket public with public SELECT policy; student images can bypass signed URL checks. Affected: Student, Admissions, ID Card, Parent Portal. Root cause: bucket/policy remains public while upload returns public URLs. Fix only after isolated private-bucket compatibility tests and explicit Production approval.
- **SEC-002 — HIGH / FAIL:** live `upload-school-asset` v6 cache policy differs from main; deployed cache is public immutable for all uploads. Main's conditional no-store is still insufficient while bucket and returned URL are public. Reconcile code and private-storage design before deploy.
- **SEC-003 — HIGH / FAIL:** deployed `google-login` v3 has no bounded request body/rate limit and source is absent from main. Recover/version-control source and test bounded body + abuse controls in isolation.
- **AUTH-001 — HIGH / FAIL:** `rpc_get_books` and `rpc_get_chat_messages` omit `must_change_password` enforcement. Session and school scope checks exist, but first-login restriction is bypassable through direct RPC.
- **AUTH-005 — MEDIUM / FAIL:** `rpc_get_chat_messages` has no explicit `communication.view` check. All seven operational roles currently have that grant, but revocation/least-privilege changes would not be enforced by the RPC.
- **DATA-001 — HIGH / BLOCKED:** 222 live migration records vs 180 main files; 122 live names and 80 source names do not match after normalized-name comparison. PR #359/#361 migrations are live but unmerged; main-only concurrency migrations are not live. Formal version/name mapping is required before any migration rollout.
- **AI-004 — HIGH / BLOCKED:** Production/Sandbox SCMS workflows archived; current graph, versions and execution history inaccessible; UI still points to Production webhook path.
- **AI-005 — HIGH / BLOCKED:** live `rpc_get_ai_chat_context` absent; PR #360 remains draft. Manual Staff Chat path and AI context path are not at verified parity.
- **EDGE-001 — MEDIUM / FAIL:** student photo signed URL function reads full body before 32 KB check.
- **UI-001 — LOW / FAIL:** `page-insights` missing from page-coverage unit contract (17/18).
- **PROCESS-001 — HIGH / FAIL:** main branch protection and required status checks disabled; CI success is not enforced as a merge gate.
- **LOC-001 — MEDIUM / NOT REVALIDATED:** Shan locale remains in prior ledger as not implemented; no locale source review was performed this run.

### H. Completed, pending and untested

- **Completed & independently verified this run:** live repository/PR/branch/CI baseline; Supabase project/schema/RLS/Storage/function grants and selected function definitions; 117-action registry counts; authorization proof/idempotency/confirmation counts; Edge Function versions/source comparisons; page-shell/test inventory; n8n workflow accessibility and endpoint source.
- **Fixed but not yet verified this run:** none.
- **Previously completed but still awaiting separate release gates:** PR #359/#361 live migrations are present, but source is not merged to main; CI success does not replace authenticated n8n/staging E2E.
- **NOT TESTED/BLOCKED:** complete page/action inventory; all 70 JS file behavior traces; all 1,331 public function call graph; full 9-role × 6-school × module/action runtime matrix; cross-school read/write/delete/concurrency tests; mobile/accessibility/browser tests; current n8n node graph/executions/catalog parity; authenticated staging E2E.

### I. Remediation and safety record

- No application source file or PR branch was changed.
- No PR opened, updated, marked ready, or merged.
- No Supabase schema, migration, data, Storage bucket or policy mutation.
- No Edge Function deployed.
- No n8n workflow unarchived, edited, published, activated or deactivated.
- No webhook/UI endpoint changed.
- No live Production test write, destructive request, guessed-ID test or record cleanup.
- No session token, password, key or credential value stored or reported.
- Only this append-only ledger on `audit/scms-comprehensive-engineering-ledger` is being updated.
- Controlled remediation was deferred because the existing PR queue is unresolved, no authenticated staging backend/test accounts exist, and the highest-risk fixes affect Production Storage/authorization boundaries. The user's rule against opening a new PR before existing PR work is completed remains enforced.

### J. Next priority order

1. P0: design and test a private `student-photos` bucket rollout with synthetic fixtures across Student, Admission, ID Card and Parent Portal; do not change Production Storage without approval.
2. P0: restore read-only access to the correct n8n SCMS workspace and reconcile archived workflow state with the Production endpoint; do not unarchive/activate or switch endpoints.
3. P0: resolve the existing PR queue in order; no new PR while #359/#360/#361 remain unresolved. Do not merge without explicit approval.
4. P1: prepare isolated negative tests and a minimal fix for first-login password gate and `communication.view` enforcement in direct RPCs.
5. P1: map the 222 live migration records to 180 main files; separately review the two main-only concurrency migrations before any approved rollout.
6. P1: recover `google-login` source, align deployed `upload-school-asset` with reviewed source, and add bounded body/rate-limit tests.
7. P1: provision a truly isolated staging backend and synthetic role/school accounts before authenticated E2E.
8. P2: complete exact 117-action catalog/registry/policy comparison and current `get_books` formatter verification once n8n workflows are accessible.
9. P2: add `page-insights` unit coverage, then continue module/action inventory, mobile/accessibility and Shan localization review.



## Run 2026-11-13 — comprehensive baseline refresh

### Source snapshot

Observation window: Supabase database snapshot at `2026-11-12T21:26:53Z` (Myanmar time 2026-11-13 03:56:53); Security Advisor snapshot at `2026-11-12T21:32:10Z` (Myanmar time 2026-11-13 04:02:10). GitHub and n8n reads were performed during this run.

| Source | Current evidence |
|---|---|
| GitHub repository | `sangfa727-sketch/scmsv12`, private, default branch `main` |
| Main HEAD | `5d6fa5d3047bcd49ca3342c84fbf350faeabd917`; commit timestamp `2026-11-01T13:02:10Z`; unchanged from prior ledger baseline |
| Repository activity | API `pushed_at=2026-11-11T21:21:58Z`; this is repository activity, not proof that main moved |
| Branch protection | Main `protected=false`; GitHub branch response reports protection disabled and required status checks off |
| Open PRs | 9 open: #361, #360 (draft), #359 (draft), #358, and five older Capacitor Dependabot PRs (#9, #8, #7, #6, #5). No PR created or merged |
| Current PR heads | #361 `f61943497ec4918ff7e58ce57725b47ec989af4f`; #360 `ddbcf2f72685feaee88d70b98a9e94f2084fbb9d`; #359 `1fd9f042bcde366fab0a0525a07189a16f0ffab7`; #358 `de9af84771f0590f3cdd72068db8bc216d6de7d3` |
| CI | Latest scheduled `SCMS tests` run #43136424020 completed success on main SHA above; Vercel commit statuses for main and PR heads #361/#360/#359/#358 are success. This is not authenticated E2E evidence |
| Main repository inventory | 505 tree entries; 70 JavaScript files; 5 HTML files; 180 SQL migration files; 156 test-path files |
| Supabase project | `rszgbryucqwmrdbsgwbb`; PostgreSQL 17.6; observed at `2026-11-12T21:26:53Z` |
| Live migrations | 222 records; latest `20261109041913_harden_library_ai_rpc_integrity` |
| Live schema | 68 public base tables; RLS enabled 68/68; forced RLS 6/68; 64/68 have `school_id` or `tenant_id` |
| Public functions | 1,331; public SECURITY DEFINER 212; 0 public SECURITY DEFINER functions without a pinned search_path in this query |
| Edge Functions | 5 ACTIVE: `google-login` v3, `parent-google-login` v3, `upload-school-asset` v6, `student-photo-signed-urls` v2, `admission-photo-signed-urls` v2 |
| n8n workspace | One personal project is visible. Global workflow search returns one unrelated `My workflow`; SCMS project/workflow search returns 0 |
| Audit automation | Enabled, daily at 03:00 Asia/Yangon; current run recorded in progress when peeked |

### Page, test and integration inventory

| Layer | Current count / state | Evidence meaning |
|---|---:|---|
| Main page shells | 18/18 | Exact page IDs parsed from main `index.html` |
| Page unit coverage | 17/18 | `test/unit/page-coverage.test.js` omits `page-insights` |
| JavaScript | 70 files | Tree inventory only; not 70 full behavior traces |
| HTML entry files | 5 | Tree inventory |
| Test files | 156 | Tree path count; not all tests execute on every CI event |
| Chat API | 1 shared API file | `js/02L_api_chat.js` maps manual staff chat reads to `rpc_get_chat_messages` |
| AI Chat | 1 UI flow | `js/16_chat.js` reads `SCMS_CONFIG.N8N_AI_WEBHOOK`; live AI n8n path is inaccessible |
| AI context RPC | Missing live | `rpc_get_ai_chat_context` is absent from live public functions; PR #360 remains open/draft |
| Authenticated staging | Not provisioned | `docs/RELEASE-GATES.md` says Gate 4 cannot be claimed until isolated staging and staging-only credentials exist |

### Role, school and tenant snapshot

- Schools: 6; teacher rows: 6; represented teacher roles: admin 4, senior_teacher 1, super_admin 1.
- Class assignments: 4; subject assignments: 1; teacher-specific permission overrides: 0.
- `role_permissions`: 310 rows across 9 role keys. Allowed/denied: super_admin 47/0; admin 47/0; school_coordinator 36/6; senior_teacher 30/12; administrative_assistant 25/17; teacher 26/16; assistant_teacher 20/22; owner 3/0; school_owner 3/0.
- Only 3 of the 7 operational roles are represented by live teacher rows. No full role × school × module × action E2E was run. No production cross-school write/delete or guessed-ID tests were attempted.

### AI action registry and execution lifecycle

- Canonical registry: 117 rows; 108 active; 9 inactive.
- Among active rows, 97 have both permission and scope bindings; 11 have an RPC but null permission and null scope. The 11 active-unmapped action IDs are: `add_subject`, `add_term`, `manage_teacher_access`, `parent_portal_event_create`, `parent_portal_event_delete`, `set_my_ui_prefs`, `set_school_branding`, `set_school_cover`, `set_school_logo`, `set_teacher_photo`, `update_school_config_web`.
- This is not evidence of an authorization bypass: the existing permission-binding contract and static tests define unmapped actions as fail-closed. However, 11 active registry rows are not executable under the required permission/scope contract, and a live action-by-action execution test was not run. The prior ledger statement “0 active unmapped” is stale under the stricter definition of requiring both permission_key and scope_type; do not interpret the old metric as proof that every active action is fully mapped.
- Authorization proofs: 16 total, all completed; idempotency rows: 19 (18 completed, 1 failed, 0 reserved); confirmations: 9 (5 consumed, 4 cancelled, 0 pending).
- `rpc_ai_execution_reserve` and `rpc_ai_execution_complete` have pinned search_path and session/password/school checks in the inspected definitions. Direct action-by-action catalog parity with n8n remains BLOCKED.

### Findings and status

- **SEC-001 — CRITICAL / FAIL:** `student-photos` bucket is `public=true`; `storage.objects` has public SELECT policy `public read student photos` with predicate only `bucket_id='student-photos'`. A direct public-bucket boundary bypasses signed-URL authorization. Affected Student, Admissions, ID Card and Parent Portal photo paths. No Storage mutation performed.
- **SEC-002 — HIGH / FAIL:** deployed `upload-school-asset` v6 differs from main source. Live source uses `Cache-Control: public, max-age=31536000, immutable` and returns a public object URL; main source has a conditional cache-control value including `private, no-store`, but still constructs a public object URL. Bucket privacy remains the primary defect; cache headers alone do not fix it.
- **SEC-003 — HIGH / FAIL:** deployed `google-login` v3 has no corresponding main source file (GitHub 404), `verify_jwt=false`, unbounded `req.json()`, and no rate-limit/body-bound implementation found in the Edge source. Live `rpc_google_login` also has no visible rate-limit marker. Recover/version-control the exact deployed source before any remediation.
- **AUTH-001 — HIGH / FAIL:** live `rpc_get_books(text)` and `rpc_get_chat_messages(text,text,integer)` both derive school from the session and call permission checks as noted, but neither checks `must_change_password`. A first-login session can reach these direct RPC paths despite the intended first-login restriction.
- **AUTH-005 — MEDIUM / FAIL:** `rpc_get_chat_messages` has no `web_has_permission` check. Current role grants show communication.view for the operational roles, but the RPC does not enforce future revocation/least-privilege changes.
- **AUTH-006 — MEDIUM / BLOCKED:** live `rpc_google_login` definition has no `FOR UPDATE`, advisory transaction lock, or conditional `redeemed_at IS NULL` update detected around invite redemption; `rpc_generate_school_id` has no advisory lock detected. Concurrent invite redemption/school-ID generation was not tested. Treat as a race-risk requiring isolated concurrency reproduction, not as a confirmed exploit.
- **AI-004 — HIGH / BLOCKED:** Production workflow `57DeEQ1Vbmei0KZN` and former Sandbox `SIkhKoTi6wHg51aZ` both return archived/inaccessible errors. SCMS workflow search returns 0; execution queries for both return archived errors; global execution search returns 0 records. Current node counts, versions, graph and webhook/manual execution history are NOT TESTED.
- **AI-005 — HIGH / BLOCKED:** main config points production AI chat to `https://startlight.app.n8n.cloud/webhook/scms/v12/ai`; live `rpc_get_ai_chat_context` is absent; PR #360 remains draft. Manual Chat RPC path and AI Chat webhook path are not at verified parity.
- **AI-REG-001 — MEDIUM / FAIL-CLOSED POLICY GAP:** 11 active registry rows have null permission/scope as listed above. Existing migration/test contracts intentionally fail unmapped actions closed; exact runtime rejection for each of the 11 was not executed. Preserve the deny-by-default behavior.
- **DATA-001 — HIGH / BLOCKED:** live migration ledger 222 vs main migration files 180. Current name-only reconciliation after stripping timestamp prefixes finds 69 matching names, 152 distinct live names not present in main, and 109 distinct main names not present in live; only 4 exact version+name pairs match. These are reconciliation signals, not proof of missing migrations; the previous ledger's 99/122/80 comparison is not reproducible under this method. Formal alias/version mapping is required before any migration rollout.
- **EDGE-001 — MEDIUM / FAIL:** live and main `student-photo-signed-urls` v2 source match exactly, but it calls `req.text()` before enforcing the 32 KB body limit, so oversized input is fully buffered before rejection.
- **CONFIG-001 — MEDIUM / NOT TESTED:** staging config in `js/01_config.js` requires Supabase URL/anon, N8N_WEBHOOK and N8N_BOOTSTRAP, but does not require `N8N_AI_WEBHOOK`; `js/16_chat.js` reads that value for AI Chat. A staging deployment may therefore pass config validation while AI Chat has no endpoint. No staging deployment was available to test.
- **UI-001 — LOW / FAIL:** `page-insights` exists in main `index.html` but is absent from the 17-page unit coverage list.
- **PROCESS-001 — HIGH / FAIL:** main branch protection and required checks remain disabled. CI success is not enforced as a merge gate.
- **ADVISORY-001 — INFO / REVIEW:** Security Advisor reports 45 RLS-enabled/no-policy lints. No policy means direct client access is denied by default; these are not automatically exposure findings. Review SECURITY DEFINER/service-role callers individually rather than adding broad policies.
- **LEDGER-001 — MEDIUM / FAIL:** this ledger file's prior entry is Run 2026-11-10; it contains no Run 2026-11-12 section despite the previous conversation report claiming a verified 2026-11-12 ledger commit at the existing branch head. This run appends a new durable record; prior history is preserved.

### Completed and independently verified this run

- Refreshed GitHub main SHA, branches (first 100 returned), open PRs, PR head SHAs, Vercel statuses, scheduled CI run and branch-protection state.
- Read prior ledger content before append; confirmed its last recorded run was 2026-11-10.
- Refreshed live Supabase migrations, public tables/RLS, Storage buckets/policies, critical RPC definitions, role grants, AI registry/lifecycle counts and Edge Function versions.
- Refreshed main repository tree, page IDs, page-coverage test, Chat API/UI, staging/production endpoint config, release gates and selected Edge Function source files.
- Compared live and main source for `upload-school-asset` and `student-photo-signed-urls`; confirmed `google-login` source is absent from main.
- Searched n8n project/workflows/executions and retried both historical workflow IDs; both remain archived/inaccessible.
- No application source fix was made; no test was represented as run in this audit.

### Fixed but not verified

- None in this run.

### Remediation and safety record

- No new branch or PR created; existing PR queue remains unresolved (#359/#360/#361 plus other open PRs).
- No PR updated, marked ready, merged, or deployed.
- No Supabase schema, migration, data, Storage bucket/policy, or Edge Function changed.
- No n8n workflow unarchived, edited, published, activated or deactivated.
- No production webhook/UI endpoint changed.
- No real/test record was inserted, updated or deleted.
- No guessed-ID or destructive Production test was run.
- No session token, password, API key or credential value was stored or reported.
- Only this append-only ledger on `audit/scms-comprehensive-engineering-ledger` was updated.

### Next priority order

1. P0: design and validate a private student-photo storage rollout using synthetic isolated fixtures across Student, Admissions, ID Card and Parent Portal; Production Storage change remains approval-gated.
2. P0: restore read-only access to the correct n8n SCMS workspace and reconcile archived workflows against the Production webhook; do not unarchive or activate.
3. P0: resolve the existing PR queue in order; do not open a new PR while related PRs remain unresolved and do not merge without explicit approval.
4. P1: prepare isolated negative tests and minimal fixes for first-login password gate and chat permission enforcement in direct RPCs.
5. P1: reproduce Google invite redemption and school-ID concurrency risks in an isolated PostgreSQL test before changing functions.
6. P1: recover `google-login` deployed source and reconcile all 222 live migrations against the 180 main files.
7. P1: provision a truly isolated staging backend and synthetic role/school accounts before authenticated E2E.
8. P2: complete the exact 117-action policy comparison and n8n response-format verification, including `get_books`, once workflows are accessible.
9. P2: add `page-insights` coverage, then continue the remaining page/action, mobile, accessibility and localization inventory.


## Correction 2026-11-13 — prior ledger entry verification

The Run 2026-11-13 section above incorrectly recorded **LEDGER-001** as a missing 2026-11-12 entry. A full-file heading scan after the append confirms that `## Run 2026-11-12 — Comprehensive engineering audit` was already present at line 450 before the 2026-11-13 append. The earlier conclusion came from inspecting a truncated tail, not the complete file.

- **LEDGER-001 is VOID / NOT A FINDING.**
- The 2026-11-12 audit record was present and its history remains intact.
- No prior ledger content was removed or rewritten; this correction is appended to preserve the audit trail.
