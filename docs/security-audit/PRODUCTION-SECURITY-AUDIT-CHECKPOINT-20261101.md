# SCMS v12 Production Security Audit — Living Checkpoint

- Checkpoint: 2026-11-01
- Repo: sangfa727-sketch/scmsv12
- Base inspected: main @ 5d6fa5d3047bcd49ca3342c84fbf350faeabd917 (PR #357 merge)
- Live Supabase project: rszgbryucqwmrdbsgwbb
- Mode: read-only Production audit. No live DB, Storage, Edge Function, configuration, migration, or n8n production changes.
- Purpose: resume future sessions with exact checked / partial / not-tested boundaries. Update this file after each audit session.

## Status vocabulary
- CONFIRMED-STATIC: exact live definition/catalog/grant inspected; runtime not proven.
- CONFIRMED-RUNTIME: reproducible runtime evidence saved.
- CANDIDATE: heuristic/incomplete source indicates a possible issue; not a proven vulnerability.
- PARTIAL: only representative functions or a subset reviewed.
- NOT TESTED: no verified test evidence.
- BLOCKED: environment, fixture, or approval unavailable.
- PASS is never inferred from matching source text or green CI alone.

## Executive status

| Area | Status | What is known |
|---|---|---|
| Live migration baseline | PARTIAL | Observed deployed migrations: 20261101093316 (two-phase authorization), 20261101111851 (active session guard), 20261101131504 (fail-closed action registry). No migrations applied in this audit. |
| Public RPC inventory | PARTIAL | Prior catalog inventory: 206 distinct rpc_% names / 211 signatures. Not every signature inspected. |
| Session RPC inventory | PARTIAL | One broad query: 175 signatures reference app_web_sessions; 100 directly matched shared permission/billing guard text in that query. Different query predicates yielded 167/173/175; do not merge counts. |
| First-login password gate | CONFIRMED-STATIC GAP | Shared permission helpers and billing helpers inspected do not enforce teachers.must_change_password; representative business and Chat RPCs also lack the gate. Runtime proof and full inventory pending. |
| Chat RPCs | PARTIAL | 34 rpc_chat_% signatures inventoried; 8 exact definitions inspected/rechecked in this checkpoint. No full 34-function review or cross-school runtime tests. |
| Admin/business RPCs | PARTIAL | Representative admin, student registration, academics and school-settings functions inspected. Candidate functions remain. |
| AI execution lifecycle | PARTIAL | Authorization overloads and lifecycle helper patterns inspected; lifecycle abuse tests and proof-binding design pending. |
| RLS/direct grants | PARTIAL | 44 RLS-enabled/no-policy public tables rechecked; sampled tables had no direct anon/authenticated SELECT/INSERT/UPDATE/DELETE grants. SECURITY DEFINER paths are separate. |
| Cross-school isolation | NOT TESTED | No complete School A ↔ School B runtime E2E evidence. |
| First-login regression | NOT TESTED | No runtime test yet using must_change_password=true teacher fixture. |
| CI for this checkpoint | NOT RUN | Documentation PR CI must be checked after creation; CI is not Production proof. |

## 1. Live migration and action registry facts

Observed live migrations:
- 20261101093316 — two-phase authorization
- 20261101111851 — active session guard
- 20261101131504 — fail-closed action registry

Prior AI registry snapshot:
- 117 total actions; 108 active; 97 active mapped; 11 active unmapped and fail-closed; 9 inactive.
- One active action classified multi_action_denied.
- Mapping completeness does not prove manual↔AI permission parity.

Inventory caveats:
- Prior catalog snapshots: 206 distinct public rpc_% names / 211 signatures; 208 SECURITY DEFINER signatures; 178 with anon EXECUTE.
- 167/173/175 session-reference counts and 82/100/107 helper counts came from different query predicates. They are separate snapshots, not contradictory totals.
- 117 RPC values matched the AI registry; 89 distinct RPC names did not. This is not automatically a missing-action defect; auth/session, utility, Chat, Website and internal endpoints may be excluded intentionally.

## 2. First-login password gate — priority gap

Static definitions inspected:
- private.web_has_permission checks expiry, active teacher, role/permission/overrides and school binding, but not teachers.must_change_password.
- private.web_has_student_class_permission delegates to web_has_permission; no separate password gate found.
- private.web_has_student_permission checks session/student school binding but no first-login gate found.
- private.web_has_health_student_permission checks expiry, active teacher, school binding and health permission, but no first-login gate found.
- _billing_session and _billing_admin_session do not enforce the first-login gate in inspected definitions.
- Representative business RPCs rpc_admin_list_teachers, rpc_add_health_visit, rpc_upsert_health_profile, rpc_create_invoice and rpc_record_payment had no gate in inspected source.
- Chat scan found 0/34 textual mentions of must_change_password. A text mention is not proof of enforcement; a lack of mention is a gap candidate pending helper call-graph/runtime verification.
- rpc_change_password is an intentional exception. Login, session verify, logout and restricted bootstrap may also need to remain available to reach the password-change UI.
- Preserve parent/mobile token flows; gate teacher web sessions only after session-class use is proven.

Required policy (not implemented): deny all teacher-web business operations by default until password change. Allow only minimum auth/session lifecycle: login, verify, logout, rpc_change_password and restricted bootstrap. Student, Attendance, Billing, Admin, Chat, Telegram, AI execution and other business operations remain denied until the flag is false.

Required tests: must-change teacher login/verify/restricted bootstrap/password change; deny all business/Chat/AI calls before change; allow only granted role permissions afterward; reject expired/inactive/stale-role/reassigned-school sessions; preserve parent/mobile flows.

Status: CONFIRMED-STATIC GAP / NOT TESTED AT RUNTIME / NOT IMPLEMENTED.

## 3. Chat RPC audit

Inventory: 34 rpc_chat_% signatures:
rpc_chat_admin_grade_targets, rpc_chat_announcement_create, rpc_chat_announcement_list, rpc_chat_announcement_mark_read, rpc_chat_department_admin_set_members, rpc_chat_department_admin_upsert, rpc_chat_department_list, rpc_chat_department_mark_read, rpc_chat_department_open, rpc_chat_department_send, rpc_chat_direct_conversations, rpc_chat_direct_mark_read, rpc_chat_direct_messages, rpc_chat_direct_open, rpc_chat_direct_send, rpc_chat_grade_list, rpc_chat_grade_mark_read, rpc_chat_grade_open, rpc_chat_grade_send, rpc_chat_grade_targets, rpc_chat_group_create, rpc_chat_group_list, rpc_chat_group_mark_read, rpc_chat_group_open, rpc_chat_group_send, rpc_chat_inquiry_create, rpc_chat_inquiry_list, rpc_chat_inquiry_mark_read, rpc_chat_inquiry_open, rpc_chat_inquiry_send, rpc_chat_inquiry_update, rpc_chat_recipient_preview, rpc_chat_send, rpc_chat_staff_directory.

Aggregate text-pattern query:
- 33/34 expiry mentions; 33/34 active-status mentions; 31/34 role-parity-pattern matches; 0/34 password-gate mentions.
- rpc_chat_send is a legacy/service_role-only endpoint, not a normal teacher-session RPC.
- These counts are triage only, not proof of secure enforcement.

Exact definitions inspected/rechecked:
- rpc_chat_grade_targets: session joins teacher by teacher ID, matching school and role; non-admin targets limited by active class assignments. Earlier heuristic concern about missing role parity was withdrawn after exact source review.
- rpc_chat_direct_messages: validates session/active teacher/school/role; requires caller conversation membership; reads only same-conversation, same-school rows; clamps limit to 1–200.
- rpc_chat_direct_send: validates session and caller membership; checks recipient active; validates reply target in same conversation and school; writes with session school/teacher.
- rpc_chat_direct_mark_read: updates only caller membership row for the conversation and school.
- rpc_chat_direct_open: target must be active and same-school; prevents self-message; conversation key is school-scoped.
- rpc_chat_announcement_mark_read: updates only recipient row matching announcement, teacher and school.
- rpc_chat_inquiry_update: admin/super_admin only; ticket and assignee same-school.
- rpc_chat_recipient_preview: grade/teacher-targeted preview is admin-only; returned teachers/classes are same-school.
- Prior source review suggested group membership and school scoping, department membership/admin scoping, and inquiry creator/member/admin checks. Exact per-function evidence remains incomplete.

Remaining Chat checklist:
- [ ] Exact definition review for all remaining Chat RPCs and a 34-row evidence matrix.
- [ ] Trace conversation/group/department/ticket/announcement/message/recipient/teacher IDs for IDOR/BOLA.
- [ ] Verify group membership mutations and department membership administration are same-school/admin-only.
- [ ] Verify inquiry creator/member/assignee transitions and state changes.
- [ ] Runtime School A token + School B IDs; non-member read/send; inactive/expired; wrong reply/message IDs; recipient spoofing; stale role; first-login gate.
- [ ] Save reproducible SQL/API tests and CI links.

Status: PARTIAL STATIC REVIEW / RUNTIME NOT TESTED / PASSWORD-GATE GAP.

## 4. Admin and business RPC review

Exact definitions previously inspected:
- Admin: rpc_admin_create_invite, rpc_admin_create_teacher, rpc_admin_create_teacher_v2, rpc_admin_list_invites, rpc_admin_list_teachers, rpc_admin_reset_teacher_password, rpc_admin_revoke_teacher_card, rpc_admin_set_teacher_login_name, rpc_admin_update_teacher_profile.
- Student/academics: rpc_register_student, rpc_add_subject, rpc_add_term.
- School settings: rpc_set_school_branding, rpc_update_school_config_web.

Positive static observations:
- Inspected admin create/list/reset/revoke/login-name functions checked active session, school/role parity, admin role and same-school targets.
- rpc_admin_update_teacher_profile constrained target to same school and prevented non-super_admin promotion to admin/super_admin or changes to a super_admin target.
- rpc_register_student checked active teacher, school/role parity and web_has_student_class_permission(..., 'students.edit', p_class); duplicate lookup and insert were school-scoped.
- rpc_add_subject/rpc_add_term required admin/super_admin and scoped operations to session school.
- rpc_set_school_branding/rpc_update_school_config_web required admin and scoped settings to session school.

Candidate functions needing exact follow-up (not proven vulnerable):
- rpc_telegram_connect_start / finish / disconnect: session expiry checked; active teacher and school/role parity appeared insufficient.
- rpc_get_monthly_summary: active teacher and expiry present; role parity candidate.
- rpc_set_school_logo / rpc_set_school_cover: admin and school checks present; session-teacher school/role parity candidate.

Status: REPRESENTATIVE STATIC REVIEW / REMAINING INVENTORY NOT COMPLETE / RUNTIME NOT TESTED.

## 5. AI execution lifecycle

Inspected:
- rpc_ai_execution_authorize has 7-arg preflight and 10-arg execution overloads.
- 7-arg preflight rejects p_confirmed=true with confirmation_proof_required; simple boolean-confirmation bypass not found.
- 10-arg path checks persisted confirmation, session, school/teacher scope, action digest, RPC, risk, permission and idempotency.
- rpc_ai_confirmation_create/consume/cancel and rpc_ai_execution_reserve/complete are SECURITY DEFINER and were executable by anon/authenticated in inspected grant snapshot.
- Lifecycle helpers do not provide the same complete business permission/first-login enforcement as business execution boundary.

Candidate risk: direct callers with valid session may manipulate confirmation/reservation/completion/audit state or pollute idempotency/audit records. This does not prove business RPC authorization bypass. Sandbox reserve/complete previously created internal idempotency/audit records; that was not a zero-write test.

Hardening direction, not implemented: bind lifecycle helpers to a DB-created authorization receipt/proof; validate session, action, RPC, digest, school, confirmation ID, risk and idempotency. Preserve current n8n anon + session-token contract until a safe replacement exists. Do not blanket revoke anon EXECUTE.

Status: PARTIAL STATIC REVIEW / RUNTIME ABUSE TESTS NOT COMPLETE / NO LIVE CHANGE.

## 6. RLS, grants and SECURITY DEFINER

- Security Advisor previously reported 44 public tables with RLS enabled but no policies.
- Read-only recheck found no direct anon/authenticated SELECT/INSERT/UPDATE/DELETE grants on those sampled tables. In that sample, RLS with no policies is deny-by-default for direct browser table access; SECURITY DEFINER RPCs remain separate.
- Prior snapshot: 178 SECURITY DEFINER functions executable by anon. This is not itself a vulnerability because SCMS intentionally exposes some session-token RPCs.
- Do not blanket revoke EXECUTE. Review caller contract, session, permission, school scope and frontend usage per function.
- search_path/schema CREATE privilege hardening is not complete.

Status: PARTIAL CATALOG REVIEW / FULL RPC + RUNTIME AUDIT NOT TESTED.

## 7. Not completed / not tested

- [ ] Full source review of all public RPC signatures and overloads.
- [ ] Full helper call graph, including teacher web vs parent/mobile session classes.
- [ ] First-login exception allowlist, implementation and runtime regression.
- [ ] 34/34 Chat exact-definition evidence matrix.
- [ ] School A ↔ School B runtime E2E for Student, Teacher, Parent, Chat, Billing, Health, Website and AI.
- [ ] Inactive/deleted teacher, expired/revoked session, stale role, school reassignment, IDOR/BOLA and privilege escalation tests.
- [ ] Parent/mobile compatibility tests for teacher-web password gate.
- [ ] Telegram RPC exact follow-up and abuse tests.
- [ ] Logo/cover and monthly-summary exact follow-up.
- [ ] AI confirmation/reserve/complete lifecycle abuse tests and proof-binding design.
- [ ] Storage privacy, signed URL, cache/CDN and legacy URL consumer audit.
- [ ] Edge Function auth/rate-limit/monitoring audit.
- [ ] Migration file ↔ live schema/effect reconciliation.
- [ ] Backup/restore, rollback and operational recovery verification.
- [ ] CI/E2E evidence for this checkpoint.

## 8. Resume order

1. Read this file first; inspect latest main SHA, active PRs and live migration ledger.
2. Complete exact-definition review for remaining Chat RPCs; build all 34 evidence rows.
3. Inventory all shared-helper callers and direct-session business RPCs for first-login gate; classify auth exceptions and preserve parent/mobile.
4. Build isolated first-login, cross-school IDOR/BOLA, stale session/role/school and Chat membership regression tests.
5. Inspect remaining Admin/business/Telegram/Settings candidates.
6. Complete AI lifecycle helper review separately from manual business authorization.
7. Update this file with exact functions, test IDs, commit SHA, live snapshot, CI run URL and explicit NOT TESTED items.
8. Only after audit evidence is complete, propose a narrowly scoped implementation PR. No live migrations, Storage/Edge Function changes, n8n production publish or merge without the relevant explicit approval.

## Change log — 2026-11-01

- Reconfirmed deployed migration history: 20261101093316, 20261101111851, 20261101131504.
- Broad session-function scan: 175 signatures reference app_web_sessions; 100 directly matched shared permission/billing helper text in that query; 13 textual mentions of must_change_password (not 13 proven gates).
- Chat inventory: 34 rpc_chat_% signatures; aggregate text scan 33 expiry, 33 active-status, 31 role-parity-pattern, zero password-gate mentions.
- Exact definitions rechecked: rpc_chat_grade_targets, rpc_chat_direct_messages, rpc_chat_direct_send, rpc_chat_direct_mark_read, rpc_chat_direct_open, rpc_chat_announcement_mark_read, rpc_chat_inquiry_update, rpc_chat_recipient_preview.
- Corrected earlier heuristic: rpc_chat_grade_targets does contain session-teacher school and role parity checks.
- No live DB changes, migration deployment, code change, n8n production publish or cross-school runtime test performed during this Live DB audit.


## Follow-up checkpoint — 2026-11-01 (continued Chat source review)

### GitHub checkpoint integrity
- Verified branch `docs/production-security-audit-checkpoint-20261101` exists at commit `8a9a6c1d7f6cfd2a8edea4211e29532a55865cc2`.
- Verified it is exactly 1 commit ahead of `main` and 0 commits behind at time of check; the sole changed file is this audit checkpoint.
- `main` remains at `5d6fa5d3047bcd49ca3342c84fbf350faeabd917`.
- No PR was created. Five unrelated Dependabot PRs (#5–#9) were open; follow the one-open-PR-at-a-time rule before opening another PR.
- Commit status showed a Vercel success context only. No GitHub Actions CI run was confirmed for this docs commit. Do not call CI Green.

### Chat aggregate source-pattern recheck
Live catalog query returned 34 `rpc_chat_%` signatures:
- 33 teacher-session RPCs: all 33 contain expiry, active-teacher, session-school parity and session-role parity patterns.
- 33/33 teacher-session RPCs contain no textual `must_change_password` reference.
- All 34 signatures are SECURITY DEFINER.
- 33 signatures grant EXECUTE to anon and authenticated; `rpc_chat_send` is service_role-only and is not a normal teacher-session endpoint.
- These are catalog/source-pattern counts; exact helper call graph and runtime tests are still required. Pattern scan alone is not a PASS.

### Additional exact definitions inspected
- `rpc_chat_announcement_create`: verifies session-teacher school/role parity; requires `communication.send` or admin/super_admin; recipient resolution and inserted announcement/recipient rows are scoped to session school.
- `rpc_chat_department_send`: verifies session, active teacher, school/role parity; admin may send to active same-school department; non-admin must be an active department member.
- `rpc_chat_group_create`: verifies active session and school/role parity; creates group under session school and only inserts active same-school members. It does not require admin role or a dedicated permission in the inspected definition; confirm intended product policy (candidate, not automatically a vulnerability).
- `rpc_chat_grade_targets`: exact source confirms session-teacher school and role parity. Earlier regex false negative was caused by alias/order variation; withdrawn.
- `rpc_chat_recipient_preview`: exact source confirms session-teacher school and role parity; grade/teacher previews require admin/super_admin; returned teachers/classes are same-school.
- `rpc_chat_inquiry_update`: admin/super_admin only; ticket and assignee are same-school. Functional edge case: when `p_assigned_teacher_id` is omitted/NULL, the update statement sets `assigned_teacher_id=NULL`, which may unintentionally clear an existing assignee during status-only updates. Validate caller behavior and intended contract; not a tenant-isolation finding.
- `rpc_chat_department_admin_set_members` and `rpc_chat_department_admin_upsert`: admin/super_admin only; department and member targets are scoped to session school.
- `rpc_chat_inquiry_create`: validates optional student ID belongs to session school, creates ticket/member/message in session school.
- `rpc_chat_inquiry_list/open/send/mark_read`: same-school ticket constraints plus creator/member/admin rules were visible in inspected definitions; non-admin send requires creator or ticket membership.
- `rpc_chat_group_list/open/send/mark_read`: same-school group and membership checks were visible in inspected definitions.
- `rpc_chat_department_list/open/mark_read`: same-school department scope; non-admins require active membership; admin access is limited to active same-school departments.
- `rpc_chat_announcement_list/mark_read`: same-school recipient membership and caller-specific read-state scope.
- `rpc_chat_staff_directory`: active teachers only, filtered to session school, excludes caller.

### Remaining Chat status
- Exact definitions now inspected across the major direct, grade, group, department, announcement, inquiry and recipient paths. This is broader than the prior checkpoint but still requires a final function-by-function reconciliation against all 34 inventory rows and exact grants/overloads.
- Runtime School A ↔ School B tests, non-member IDOR tests, stale role/session tests and first-login gate tests remain NOT TESTED.
- Do not mark Chat production security PASS.


### Additional exact Chat review — grade and direct conversation paths
- `rpc_chat_admin_grade_targets`: requires admin/super_admin; active session, school and role parity; returns active student grades only for session school.
- `rpc_chat_direct_conversations`: requires session parity; lists only conversations where caller is a member, peer member is in same school, peer teacher is active and conversation/message rows match session school.
- `rpc_chat_grade_list`: validates session parity; grades and unread counts are session-school scoped; non-admin access limited to grades represented by classes with caller's active class assignments.
- `rpc_chat_grade_open`: validates session parity; requires grade to exist in caller's school and be within caller's active class assignments unless admin; messages are same-school and grade-scoped; limit clamped to 1–100.
- `rpc_chat_grade_send`: same grade authorization as open; inserts sender identity and school from session, not caller-supplied identity.
- `rpc_chat_grade_mark_read`: same grade authorization; read-state upsert uses session school and teacher identity.
- Exact source review corrected an aggregate heuristic: `rpc_chat_grade_targets` and `rpc_chat_recipient_preview` both do enforce school and role parity; the earlier text-pattern scan missed alias/order variants.

### Functional contract candidate
- `rpc_chat_inquiry_update` always assigns `assigned_teacher_id=p_assigned_teacher_id`. If clients omit this optional argument while only changing status, an existing assignee is cleared. Before changing code, inspect frontend callers and decide whether NULL means “clear assignment” or “leave unchanged”; if both are needed, use an explicit clear flag or distinguish omitted vs explicit NULL.
- `rpc_chat_group_create` allows any active teacher to create a PROJECT/EVENT group and invite active same-school teachers; no admin/permission gate appears in the exact definition. This may be intended collaboration behavior. Confirm product policy and test that only same-school active teachers can be added.


## Follow-up checkpoint — 2026-11-01 (first-login gate inventory expansion)

A fresh read-only query across public functions whose definitions reference `app_web_sessions` returned 175 signatures. The query now explicitly counted all four shared web permission helpers plus billing helper calls; therefore its counts supersede only the earlier narrower query where the criteria differed.

- 175 session-function signatures.
- 102 directly contain a call/pattern for a shared permission/student/health/billing guard.
- 73 do not contain those shared-helper text patterns.
- 13 contain a textual `must_change_password` mention (not proof of enforcement).
- 100 of the 102 shared-guard callers contain no textual `must_change_password` mention.
- 60 direct-session, no-shared-guard-text, no-password-gate-text functions remain business/security review candidates after excluding 10 auth/session exception candidates. This list includes Admin, Chat, AI lifecycle, legacy Chat, Telegram, Settings and monthly-summary endpoints; it is not a confirmed 60-vulnerability count.
- The prior “100/175” metric came from a narrower shared-helper query; the current 102/175 metric uses a broader explicit helper set. Keep both as historical query snapshots, and use 102 for this current query definition.

### Next first-login gate work
1. Inspect exact definitions and caller contracts for the 10 auth/session exception candidates: email/Google/teacher login, session verify/logout, password change and bootstrap-related functions.
2. Build the teacher-web-only gate contract without affecting parent/mobile tokens.
3. Separate the 60 direct-session candidates into (a) business RPCs requiring direct gate, (b) helper-delegating/indirect controls, and (c) intentional auth/AI lifecycle exceptions.
4. Trace every shared-helper caller before proposing any central helper change.
5. Do not implement or deploy until the full caller matrix and regression tests are complete.


## Follow-up checkpoint — 2026-11-01 (auth lifecycle and bootstrap exact review)

### Auth lifecycle definitions inspected
- `rpc_email_login`, `rpc_teacher_login`, `rpc_teacher_login_by_login_name`, `rpc_teacher_web_login`: authenticate credentials/challenge, require active teacher, create teacher web session and return `must_change_password`. These are intentional login exceptions; they do not themselves enforce a business-operation gate.
- `rpc_google_login`: linked Google login creates session and returns `must_change_password`; invite/new-school paths create accounts with the flag false. Preserve the flag for existing linked users.
- `rpc_email_signup`: invite/new-school registration creates accounts with `must_change_password=false`; not a first-login reset path.
- `rpc_web_session_verify`: validates expiry, active teacher, session-school parity and session-role parity; returns `must_change_password`. It also refreshes session expiry to 30 days even while the flag is true. Consider shorter/restricted session lifetime during mandatory password change, but do not break the change-password flow.
- `rpc_change_password`: validates session expiry, active teacher and school/role parity. If `must_change_password=true`, it intentionally skips old-password verification; otherwise it verifies old password. It hashes the new password via `_scms_hash_password`, which enforces minimum length 6, then clears the flag and stamps `password_changed_at`.
- `rpc_web_logout`: deletes the supplied session token; lifecycle exception.
- `rpc_web_bootstrap`: **not restricted for first-login**. It validates session/active teacher/school/role parity but does not inspect `must_change_password`. It returns teacher identity/profile fields, school name/config, all active school classes, teacher assigned classes/subjects, computed permission list and admin flag, and extends session expiry by 30 days. Therefore a teacher whose login response says `must_change_password=true` can still call the full bootstrap endpoint according to the static definition. Runtime reproduction is still required, but this is a high-priority confirmed static policy gap.
  
### Gate design implications
- A restricted bootstrap path does not currently exist in the inspected `rpc_web_bootstrap` definition. Add an explicit limited response branch or a separate restricted bootstrap endpoint in a future implementation design; do not simply hide the UI.
- Login, session verify, logout and password change remain required exceptions.
- Full bootstrap and all business RPCs must be denied or minimized until password change succeeds.
- Preserve parent/mobile authentication separately; current findings concern `app_web_sessions` teacher-web sessions.
- Password-change function allows a 6-character minimum through `_scms_hash_password`; review whether current product password policy should be stronger, but do not silently change compatibility requirements.

Status: AUTH EXCEPTION SOURCE REVIEW COMPLETE FOR THE 10 CANDIDATE FUNCTIONS / FULL BOOTSTRAP STATIC GAP CONFIRMED / RUNTIME NOT TESTED / NO IMPLEMENTATION.


## Follow-up checkpoint — 2026-11-01 (remaining admin lifecycle RPCs)

### Exact definitions inspected
- `rpc_admin_create_teacher_card`: requires valid active same-school admin session with session/teacher role parity; target teacher is constrained to session school; non-super_admin cannot issue a card for a super_admin; target must be active and have email. Generates a random 24-byte token, stores SHA-256 hash, revokes prior non-revoked cards for that teacher, returns raw token once.
- `rpc_admin_deactivate_teacher`: requires active admin/super_admin with session-school/role parity; forbids self-deactivation; target constrained to same school; non-super_admin cannot deactivate super_admin; sets target inactive and expires all that teacher's web sessions in same school; writes audit log.
- `rpc_admin_reactivate_teacher`: same admin and same-school target constraints; non-super_admin cannot reactivate super_admin; only transitions inactive → active; writes audit log. It does not create a new session for the reactivated teacher.

### Card concurrency candidate
Read-only index inspection of `teacher_id_cards` found primary key on card_id, unique token_hash, and non-unique teacher/school indexes; no partial unique index enforcing one active card per teacher was found. Because card creation revokes prior active cards and then inserts a new row without an explicit teacher-row/card-row lock in the inspected definition, two concurrent admin requests may race and leave more than one non-revoked card. This is a **concurrency candidate**, not a reproduced defect. Verify intended one-active-card invariant and run concurrent transaction test before proposing a unique index/locking change.

### Admin lifecycle status
These three previously outstanding direct-session Admin functions now have exact static review. They enforce same-school target and role hierarchy in source. First-login password gate remains absent in their definitions; runtime tests and central gate design remain pending.


## Follow-up checkpoint — 2026-11-01 (Telegram teacher-link lifecycle)

### Exact definitions inspected
- `rpc_telegram_connect_start`: checks only that an `app_web_sessions` row exists and is unexpired; it does not join `teachers` to verify active status or session-school/role parity. It creates a 16-byte random hex token in `app_sessions` with status `pending_connect`, but no explicit expiry is stored for that pending token.
- `rpc_telegram_connect_finish`: checks only session token expiry, then selects `telegram_id,status` from `app_sessions` by connect token. It requires a non-null Telegram ID but does not require `status='pending_connect'`, does not validate token age, does not consume/delete the connect token, and does not join the teacher to validate active status or school/role parity. It prevents linking a Telegram ID already linked to a different teacher, then updates `teachers.telegram_id` by teacher_id only.
- `rpc_telegram_disconnect`: checks only session token expiry and updates `teachers.telegram_id=NULL` by teacher_id; no active-teacher or session-school/role parity check.
- `app_sessions` columns include token, telegram_id, teacher_id, teacher_name, school_id, status, created_at, linked_at and last_seen_at. Indexes include token PK and (token,status); no explicit expiry column or one-time-consumption marker was found in the inspected table definition.

### Static security findings
1. All three RPCs lack the same teacher-active + session-school/role parity validation used by other teacher web RPCs. A still-unexpired stale/mismatched session can reach Telegram link/unlink operations according to the source.
2. `rpc_telegram_connect_finish` does not bind the supplied token to the expected `pending_connect` status, does not enforce age/expiry, and does not consume it. This creates a token lifecycle/replay candidate. No exploit has been reproduced.
3. `rpc_telegram_connect_start` can create pending tokens without an explicit expiry field; retention/cleanup behavior needs review.
4. Teacher target update is by teacher_id only; add explicit `school_id=v_sess.school_id` after validating the session-teacher binding as defense in depth.

### Required remediation design (not implemented)
- Validate session + teacher active + exact school/role parity in all three functions.
- In finish, require token row status exactly `pending_connect`, non-null telegram_id, unexpired created_at window, and atomically consume the token (status transition / delete / consumed_at) in the same transaction as linking.
- Prevent race/replay with row lock and a conditional UPDATE ... WHERE status='pending_connect' RETURNING; require exactly one row.
- Define pending-connect TTL and cleanup policy; do not overload normal `linked` app_sessions tokens as connect proofs.
- Verify bot workflow writes the expected pending_connect status and that parent/teacher Telegram flows remain isolated.

Status: **CONFIRMED-STATIC CONTROL GAPS / TOKEN REPLAY CANDIDATE / RUNTIME NOT TESTED / NO LIVE CHANGE**.


## Follow-up checkpoint — 2026-11-01 (monthly summary and school branding RPCs)

### Exact definitions inspected
- `rpc_get_monthly_summary`: checks session expiry and active teacher, then returns `monthly_summary` rows filtered by `app_web_sessions.school_id` and requested/default month. It does not directly compare teacher school/role with session school/role.
- `rpc_set_school_logo` and `rpc_set_school_cover`: check expiry, active teacher and session role admin/super_admin; update only the school identified by session school_id. They do not directly compare teacher school/role with session school/role.
- `rpc_set_teacher_photo`: joins teacher by ID and session school; updates only the caller teacher row in that school. No direct role parity check, but this is a self-profile operation.

### Mitigating database trigger verified
The live `teachers` table has:
- `teachers_revoke_web_sessions_on_identity_change` AFTER UPDATE OF `school_id, role, status`.
- `teachers_revoke_web_sessions_on_delete` AFTER DELETE.

Both invoke `private.revoke_web_sessions_on_teacher_identity_change()`, which expires all unexpired `app_web_sessions` for the teacher when school, role or status changes, and on teacher deletion. This materially mitigates the stale-school/stale-admin-session scenario for the above RPCs, assuming the trigger remains enabled and all identity mutations occur through normal table updates.

### Assessment
- Direct school/role parity checks are still absent in `rpc_get_monthly_summary`, `rpc_set_school_logo`, and `rpc_set_school_cover`; record as defense-in-depth hardening candidates, not confirmed exploitable cross-tenant vulnerabilities while the identity-change trigger is active.
- Runtime tests should prove a teacher role/school/status change invalidates all existing web sessions before those RPCs can be called.
- No runtime test or code change performed.


## Follow-up checkpoint — 2026-11-01 (legacy staff chat and UI preference RPCs)

### Exact legacy chat definitions
- `rpc_get_chat_messages`: validates session expiry, active teacher and exact session-school/role parity; returns up to 200 most recent `chat_messages` rows for the session school and fixed `staff` channel. It does not check an explicit communication permission or per-user membership.
- `rpc_send_chat_message`: validates session expiry, active teacher and exact session-school/role parity; accepts only fixed `staff` channel and non-empty text up to 4,000 chars; writes teacher identity and school from the session. It does not check an explicit communication permission.
- Repository source confirms the current Staff Chat UI calls both endpoints: `js/02L_api_chat.js` wraps them, and `js/16_chat.js` loads and sends the `staff` channel through those wrappers. These are live UI paths, not dead legacy functions.
- `permission_definitions` has `communication.view` and `communication.send` (class scope); default role_permissions allow both for the standard teacher/staff roles. The legacy staff channel appears to be school-wide by design, but the RPCs do not evaluate teacher-specific overrides. Product policy must explicitly decide whether staff chat is universally available to all active staff or should honor permission overrides. Do not label this a confirmed bypass until that policy and scope contract are established.
- Runtime abuse/rate-limit tests for message flooding and large history reads have not been run.

### UI preference endpoint
- `rpc_set_my_ui_prefs` validates expiry and active teacher, then updates only the current session teacher's own `ui_prefs`; it does not compare session school/role parity. This is a self-preference operation, so no cross-tenant data mutation was identified from the inspected definition. Identity-change trigger revocation remains relevant defense in depth.

### Frontend contract note
- `js/02L_api_chat.js` sends `p_assigned_teacher_id: assignedTeacherId||null` from `updateInquiryTicket`. Combined with `rpc_chat_inquiry_update` assigning that parameter unconditionally, a status-only frontend update clears an existing assignee. This confirms the earlier functional candidate at the current main source snapshot; fix requires a deliberate API contract change and tests, not an ad hoc DB edit.

Status: LEGACY STAFF CHANNEL STATIC REVIEW COMPLETE / ACCESS POLICY CONFIRMATION AND RATE-LIMIT TESTS PENDING / UI ASSIGNEE-CLEARING REGRESSION CANDIDATE CONFIRMED BY SOURCE CONTRACT.
