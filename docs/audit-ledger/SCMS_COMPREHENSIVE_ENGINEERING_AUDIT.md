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
