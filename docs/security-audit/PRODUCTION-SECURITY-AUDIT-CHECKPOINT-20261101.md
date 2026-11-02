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
| Session RPC inventory | PARTIAL | One broad query: 175 signatures reference app_web_sessions; 102 directly matched shared permission/billing guard text in the broader query. Different predicates yielded 167/173/175; do not merge counts. |
| First-login password gate | CONFIRMED-STATIC GAP | Shared permission helpers and billing helpers inspected do not enforce teachers.must_change_password; representative business and Chat RPCs also lack the gate. Runtime proof and full inventory pending. |
| Chat RPCs | PARTIAL | 34 rpc_chat_% signatures inventoried. Major direct, grade, group, department, announcement, inquiry and recipient paths inspected; final 34-row reconciliation and runtime tests pending. |
| Admin/business RPCs | PARTIAL | Representative admin, student registration, academics and school-settings functions inspected. Candidate functions remain. |
| AI execution lifecycle | PARTIAL | Exact create/consume/cancel/reserve/complete definitions inspected. Scope checks exist, but helper endpoints accept caller-supplied proof/audit fields; authorization-receipt binding and abuse tests remain pending. |
| RLS/direct grants | PARTIAL | 44 RLS-enabled/no-policy public tables rechecked; sampled tables had no direct anon/authenticated SELECT/INSERT/UPDATE/DELETE grants. SECURITY DEFINER paths are separate. |
| Cross-school isolation | NOT TESTED | No complete School A ↔ School B runtime E2E evidence. |
| First-login regression | NOT TESTED | No runtime test yet using must_change_password=true teacher fixture. |
| CI for this checkpoint | NOT RUN | Documentation CI must be checked after commit; Vercel status alone is not GitHub Actions CI. |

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
- 33 teacher-session RPCs: all 33 contain expiry, active-teacher, session-school parity and session-role parity patterns.
- 33/33 teacher-session RPCs contain no textual must_change_password reference.
- All 34 signatures are SECURITY DEFINER.
- 33 signatures grant EXECUTE to anon and authenticated; rpc_chat_send is service_role-only and is not a normal teacher-session endpoint.
- These counts are triage only, not proof of secure enforcement.

Exact definitions inspected/rechecked:
- rpc_chat_grade_targets: session joins teacher by teacher ID, matching school and role; non-admin targets limited by active class assignments.
- rpc_chat_direct_messages: validates session/active teacher/school/role; requires caller conversation membership; reads only same-conversation, same-school rows; clamps limit to 1–200.
- rpc_chat_direct_send: validates session and caller membership; checks recipient active; validates reply target in same conversation and school; writes with session school.
- rpc_chat_direct_mark_read: updates only caller membership row for the conversation and school.
- rpc_chat_direct_open: target must be active and same-school; prevents self-message; conversation key is school-scoped.
- rpc_chat_announcement_create: requires communication.send or admin/super_admin; recipient resolution and inserted rows are scoped to session school.
- rpc_chat_announcement_list/mark_read: same-school recipient membership and caller-specific read-state scope.
- rpc_chat_department_admin_set_members/upsert: admin/super_admin only; department and member targets are scoped to session school.
- rpc_chat_department_list/open/mark_read/send: same-school department scope; non-admins require active membership; admin access is limited to active same-school departments.
- rpc_chat_group_create/list/open/send/mark_read: same-school group and membership checks; group creation has no admin/permission gate, so confirm product policy rather than declaring a vulnerability.
- rpc_chat_grade_list/open/send/mark_read: same-school grade scope; non-admin access limited to classes with active teacher assignments.
- rpc_chat_inquiry_create/list/open/send/mark_read/update: same-school ticket/student/member/assignee constraints; non-admin send requires creator or ticket membership; update is admin/super_admin only.
- rpc_chat_recipient_preview: admin/super_admin only; returned teachers/classes are same-school.
- rpc_chat_staff_directory: active teachers only, filtered to session school, excludes caller.
- rpc_chat_admin_grade_targets: requires admin/super_admin and returns active student grades only for session school.
- rpc_chat_direct_conversations: lists only caller-member conversations with same-school active peer and same-school message rows.
- rpc_chat_send is service_role-only; not a normal teacher-session endpoint.

Functional contract candidate:
- Frontend js/02L_api_chat.js sends p_assigned_teacher_id: assignedTeacherId||null from updateInquiryTicket. rpc_chat_inquiry_update assigns this parameter unconditionally. Status-only updates can therefore clear an existing assignee. Confirm desired null semantics and add tests before code change.
- Legacy Staff Chat UI calls rpc_get_chat_messages/rpc_send_chat_message. Both are school-scoped and session-parity checked, but neither checks explicit communication permission. The product policy must decide whether all active staff have school-wide access or teacher-specific overrides apply. Rate-limit/flood tests are NOT TESTED.

Remaining Chat checklist:
- [ ] Final exact 34-row inventory/definition/grant reconciliation.
- [ ] Runtime School A token + School B IDs; non-member read/send; inactive/expired; wrong reply/message IDs; recipient spoofing; stale role; first-login gate.
- [ ] Save reproducible SQL/API tests and CI links.

Status: PARTIAL STATIC REVIEW / RUNTIME NOT TESTED / PASSWORD-GATE GAP.

## 4. Admin and business RPC review

Exact definitions previously inspected:
- Admin: rpc_admin_create_invite, rpc_admin_create_teacher, rpc_admin_create_teacher_v2, rpc_admin_list_invites, rpc_admin_list_teachers, rpc_admin_reset_teacher_password, rpc_admin_revoke_teacher_card, rpc_admin_set_teacher_login_name, rpc_admin_update_teacher_profile, rpc_admin_create_teacher_card, rpc_admin_deactivate_teacher, rpc_admin_reactivate_teacher.
- Student/academics: rpc_register_student, rpc_add_subject, rpc_add_term.
- School settings: rpc_set_school_branding, rpc_update_school_config_web.
- Additional exact follow-up: rpc_get_monthly_summary, rpc_set_school_logo, rpc_set_school_cover, rpc_set_teacher_photo, rpc_set_my_ui_prefs.

Positive static observations:
- Inspected admin create/list/reset/revoke/login-name functions checked active session, school/role parity, admin role and same-school targets.
- rpc_admin_update_teacher_profile constrained target to same school and prevented non-super_admin promotion to admin/super_admin or changes to a super_admin target.
- rpc_register_student checked active teacher, school/role parity and web_has_student_class_permission(..., 'students.edit', p_class); duplicate lookup and insert were school-scoped.
- rpc_add_subject/rpc_add_term required admin/super_admin and scoped operations to session school.
- rpc_set_school_branding/rpc_update_school_config_web required admin and scoped settings to session school.
- rpc_admin_create_teacher_card generated a random 24-byte token, stored SHA-256 hash, revoked prior non-revoked cards and returned raw token once. No partial unique one-active-card index found; concurrent creation race remains a CANDIDATE, not reproduced.
- rpc_admin_deactivate_teacher/re-activate_teacher use same-school targets and role hierarchy; deactivation expires target web sessions.
- rpc_get_monthly_summary filters rows by session school and month, but does not directly compare teacher school/role with session school/role.
- rpc_set_school_logo/cover validate expiry, active teacher and admin session role but lack direct session-teacher school/role parity; writes remain scoped to session school. Identity-change trigger expires sessions on teacher school/role/status changes, so this is defense-in-depth hardening, not a confirmed exploit.
- rpc_set_teacher_photo joins teacher by ID and session school and updates only caller's own teacher row.
- rpc_set_my_ui_prefs updates only caller's own ui_prefs; no cross-tenant mutation identified.

Mitigation verified:
- teachers_revoke_web_sessions_on_identity_change AFTER UPDATE OF school_id, role, status and teachers_revoke_web_sessions_on_delete expire existing web sessions on identity changes/deletion. Runtime tests must prove the triggers remain enabled and invalidate sessions.

Status: REPRESENTATIVE STATIC REVIEW / REMAINING INVENTORY NOT COMPLETE / RUNTIME NOT TESTED.

## 5. Telegram teacher-link lifecycle

Exact definitions inspected:
- rpc_telegram_connect_start checks only app_web_sessions existence and expiry; no active teacher or session-school/role parity.
- rpc_telegram_connect_finish checks only session expiry; token lookup does not require pending_connect, does not enforce token age/expiry, does not consume/delete token, and does not join teacher for active/school/role parity. It prevents a Telegram ID already linked to a different teacher, then updates teachers by teacher_id only.
- rpc_telegram_disconnect checks only session expiry and clears telegram_id by teacher_id; no active/school/role parity.
- app_sessions has token, telegram_id, teacher_id, teacher_name, school_id, status, created_at, linked_at and last_seen_at; no explicit expiry/consumed marker found.

Required remediation design (not implemented):
- Validate session + teacher active + exact school/role parity in all three functions.
- In finish, require token status exactly pending_connect, enforce created_at TTL, and atomically consume token with a conditional UPDATE ... WHERE status='pending_connect' RETURNING; require exactly one row.
- Define pending-connect TTL and cleanup; preserve parent/teacher Telegram isolation.

Status: CONFIRMED-STATIC CONTROL GAPS / TOKEN REPLAY CANDIDATE / RUNTIME NOT TESTED / NO LIVE CHANGE.

## 6. AI execution lifecycle — exact helper review

Exact live definitions inspected in this batch:
- rpc_ai_confirmation_create(p_session_token, p_confirmation_id, p_action_digest, p_action, p_resolved_rpc, p_resolved_args, p_risk_class, p_expires_at)
- rpc_ai_confirmation_consume(p_session_token, p_confirmation_id, p_action_digest)
- rpc_ai_confirmation_cancel(p_session_token, p_confirmation_id, p_action_digest)
- rpc_ai_execution_reserve(p_session_token, p_idempotency_key, p_correlation_id, p_action, p_resolved_rpc, p_action_digest)
- rpc_ai_execution_complete(p_session_token, p_idempotency_key, p_result, p_success)

Positive controls confirmed:
- All five functions validate a live app_web_sessions token joined to an active teacher with matching teacher_id, school_id and role.
- Confirmation create rejects missing fields, restricts resolved RPC syntax to ^rpc_[a-z0-9_]+$, limits expiry to > now and <= 5 minutes, hashes the session token for session binding, and cancels previous unconsumed/un-cancelled confirmations for that session before inserting.
- Confirmation consume locks the confirmation row FOR UPDATE, checks session/teacher/school scope, exact action_digest, consumed/cancelled/expiry state, then atomically sets consumed_at. It returns the stored action/RPC/args/risk only after consumption.
- Confirmation cancel is scoped to confirmation ID + digest + hashed session + teacher + school and only cancels an open confirmation.
- Reserve scopes idempotency lookup to the supplied key, then rejects mismatched session hash, school, teacher, action, resolved RPC or digest; inserts a reserved record if no existing key.
- Complete locks an idempotency row scoped by key + session hash + school + teacher; only transitions reserved → completed/failed and writes audit_log. Replays return existing state rather than rewriting.

Residual security concerns (CANDIDATE; no runtime abuse reproduction):
- The helper functions accept caller-supplied action, resolved_rpc, resolved_args, risk_class and digest during confirmation creation; there is no direct linkage in these definitions to a DB-created authorization receipt from the 7-arg preflight or 10-arg execution authorization.
- Reserve similarly accepts caller-supplied action/RPC/digest/correlation fields and creates a reservation without independently proving that the action was authorized.
- Complete accepts caller-supplied result and success boolean, so a caller with a valid session and matching reservation can potentially write misleading execution outcome/audit data. This is audit-integrity risk, not proof that the underlying business RPC can be bypassed.
- The 10-arg rpc_ai_execution_authorize boundary was previously inspected and checks persisted confirmation, session, school/teacher scope, action digest, RPC, risk, permission and idempotency. Reconcile its exact receipt/proof contract with these helper endpoints before changing anything.
- Preserve the existing n8n anon + session-token contract until a safe replacement is designed. Do not blanket revoke anon EXECUTE.
- Confirmation create's “cancel all pending for session” behavior may be an intended single-pending-confirmation invariant; test concurrency and UX before changing it.

Required next tests/design:
- [ ] Attempt create→consume with arbitrary RPC/args/digest, then call 10-arg authorize; prove whether it rejects or accepts the forged helper-created confirmation.
- [ ] Attempt reserve without successful authorize; verify it cannot be used to invoke a business RPC and determine audit/idempotency impact.
- [ ] Attempt complete with forged result/success and inspect resulting audit integrity.
- [ ] Concurrent duplicate reserve and confirmation-create tests; verify unique conflict/row-lock behavior.
- [ ] Trace n8n caller sequence and preserve its contract while introducing receipt binding if needed.

Status: EXACT STATIC REVIEW OF FIVE HELPERS COMPLETE / CANDIDATE AUDIT-INTEGRITY AND PROOF-BINDING GAPS / RUNTIME NOT TESTED / NO LIVE CHANGE.

## 7. RLS, grants and SECURITY DEFINER

- Security Advisor previously reported 44 public tables with RLS enabled but no policies.
- Read-only recheck found no direct anon/authenticated SELECT/INSERT/UPDATE/DELETE grants on those sampled tables. In that sample, RLS with no policies is deny-by-default for direct browser table access; SECURITY DEFINER RPCs remain separate.
- Prior snapshot: 178 SECURITY DEFINER functions executable by anon. This is not itself a vulnerability because SCMS intentionally exposes some session-token RPCs.
- Do not blanket revoke EXECUTE. Review caller contract, session, permission, school scope and frontend usage per function.
- search_path/schema CREATE privilege hardening is not complete.

Status: PARTIAL CATALOG REVIEW / FULL RPC + RUNTIME AUDIT NOT TESTED.

## 8. Not completed / not tested

- [ ] Full source review of all public RPC signatures and overloads.
- [ ] Full helper call graph, including teacher web vs parent/mobile session classes.
- [ ] First-login exception allowlist, implementation and runtime regression.
- [ ] Final 34/34 Chat exact-definition evidence matrix.
- [ ] School A ↔ School B runtime E2E for Student, Teacher, Parent, Chat, Billing, Health, Website and AI.
- [ ] Inactive/deleted teacher, expired/revoked session, stale role, school reassignment, IDOR/BOLA and privilege escalation tests.
- [ ] Parent/mobile compatibility tests for teacher-web password gate.
- [ ] Telegram token replay/race/runtime tests.
- [ ] Teacher card concurrent issuance test.
- [ ] Legacy staff chat policy and rate-limit tests.
- [ ] AI confirmation/reserve/complete abuse tests and proof-binding design.
- [ ] Storage privacy, signed URL, cache/CDN and legacy URL consumer audit.
- [ ] Edge Function auth/rate-limit/monitoring audit.
- [ ] Migration file ↔ live schema/effect reconciliation.
- [ ] Backup/restore, rollback and operational recovery verification.
- [ ] CI/E2E evidence for this checkpoint.

## 9. Resume order

1. Read this file first; inspect latest main SHA, active PRs and live migration ledger.
2. Complete exact-definition review for remaining Chat RPCs; build all 34 evidence rows.
3. Inventory all shared-helper callers and direct-session business RPCs for first-login gate; classify auth exceptions and preserve parent/mobile.
4. Build isolated first-login, cross-school IDOR/BOLA, stale session/role/school and Chat membership regression tests.
5. Inspect remaining Admin/business/Telegram/Settings candidates.
6. Complete AI lifecycle proof-binding review and abuse tests separately from manual business authorization.
7. Update this file with exact functions, test IDs, commit SHA, live snapshot, CI run URL and explicit NOT TESTED items.
8. Only after audit evidence is complete, propose a narrowly scoped implementation PR. No live migrations, Storage/Edge Function changes, n8n production publish or merge without the relevant explicit approval.

## Change log — 2026-11-02

- Re-read the living checkpoint from branch docs/production-security-audit-checkpoint-20261101.
- Re-ran read-only session-function inventory; the 60-candidate count remains a prior query snapshot and must not be treated as a confirmed vulnerability count.
- Exact-read all five AI confirmation/idempotency helper definitions and recorded positive controls plus residual audit-integrity/proof-binding candidates above.
- Branch comparison at this check: 9 commits ahead, 0 behind main; main SHA 5d6fa5d3047bcd49ca3342c84fbf350faeabd917; one changed file only (this checkpoint).
- Commit status on prior checkpoint SHA showed Vercel success only; GitHub Actions CI not verified. No PR created from this audit branch.
- No live DB writes, migrations, application code changes, n8n publish, or runtime abuse tests performed.


## Follow-up checkpoint — 2026-11-02 (AI authorization boundary reconciliation)

Exact live definitions of both rpc_ai_execution_authorize overloads were re-read after reviewing the five lifecycle helpers.

Positive controls confirmed in BOTH overloads:
- Session join enforces active teacher, matching teacher_id/school_id/role, unexpired web session, AND COALESCE(teachers.must_change_password,false)=false. This is a concrete exception to the broader first-login gap: AI execution authorization itself denies a teacher who must change password.
- The 7-argument preflight validates action/RPC against active private.ai_action_execution_registry, classification, mapped permission and scope, then calls private.web_has_permission. p_confirmed=true is rejected with confirmation_proof_required.
- The 10-argument execution overload requires p_confirmed=true, non-empty confirmation ID/digest/idempotency key, 64-hex digest, deterministic execution idempotency key derived from hashed session + confirmation ID + digest, and an active registry contract with confirmation_required=true.
- It locks the confirmation row, validates session/teacher/school, consumed/not-cancelled/not-expired state, digest, action, resolved RPC and risk class; validates the stored __scms_execution_scope object and exact class/subject equality; re-checks current permission; and atomically claims execution_authorized_at once with deterministic-key replay handling.
- Both overloads exclude internal auth/session/confirmation RPCs from business-action execution.

Residual candidate clarified:
- Confirmation helper accepts caller-provided resolved_args and action_digest. The 10-arg authorizer validates the stored class/subject scope fields and action/RPC/risk against registry, but the inspected definition does not recompute action_digest from a canonical serialization of the complete resolved_args nor compare every resolved argument against the eventual business RPC arguments. Therefore digest-to-full-argument binding remains a CANDIDATE requiring end-to-end trace of the AI dispatcher and execution payload; do not call it a confirmed authorization bypass.
- The helper-created confirmation is not automatically sufficient: consume is required, and the 10-arg authorizer applies the checks above. A runtime attempt to forge helper rows and pass authorization has NOT been run.
- Lifecycle helper functions still do not check must_change_password directly. They may permit non-business confirmation/idempotency state writes for a must-change teacher, but the execution authorization boundary rejects that session. Record this as lifecycle state-integrity/abuse scope, not proof of business execution.

Corrected interpretation:
- AI execution authorize is first-login-gated in both overloads; do not include it in a claim that all AI business endpoints lack the gate.
- First-login gap remains confirmed for shared permission helpers, representative business RPCs, Chat and full rpc_web_bootstrap, but the full public RPC caller matrix is not complete.

Next verification:
- [ ] Trace frontend/n8n AI flow from canonical resolved args → digest calculation → confirmation create → consume → 10-arg authorize → final RPC invocation.
- [ ] Prove whether final RPC arguments are exactly those represented in the stored confirmation and digest.
- [ ] Runtime test arbitrary resolved_args/digest + valid action/RPC/scope; assert no unauthorized or altered-argument execution.
- [ ] Test lifecycle helper state writes for must_change_password=true session without attempting any production business mutation.

No live writes, runtime tests, migrations, app code changes or n8n publication were performed.


## 2026-11-02 — Monthly summary RPC review

Read-only live inspection of `rpc_get_monthly_summary(text,text)` completed.

- Function is `SECURITY DEFINER`, owned by `postgres`, with `search_path=public,pg_temp`.
- It checks session token and expiry and requires an active teacher. Its teacher join uses `teacher_id` only; it does not directly compare teacher school/role with session school/role.
- It filters `monthly_summary` by `school_id` taken from the session and by `year_month`. Returned rows include student ID/name/class, attendance totals and percentage, reports sent, homework count, incident count, overall grade and notes.
- It has no `must_change_password` check and no explicit permission check. EXECUTE is granted to anon, authenticated, service_role and postgres.
- `monthly_summary` has RLS enabled, not FORCE RLS; the inspected policies are service-role-only. The SECURITY DEFINER function is therefore the relevant data-access boundary, not direct browser table access.
- Static finding: valid unexpired session for an active teacher can retrieve that session school's monthly student-linked summary without a first-login gate or explicit permission check. This is a confirmed source-level gate gap; actual unauthorized impact depends on intended permission policy and has not been runtime-tested.
- Missing direct teacher/session school-role parity is a defense-in-depth candidate. Existing identity-change session-revocation trigger may mitigate stale sessions; trigger effectiveness was not runtime-tested. Cross-school leakage is NOT confirmed because returned rows are filtered by session.school_id.
- `p_year_month` is passed directly to equality filtering without format validation; malformed values appear to return no rows, but boundary behavior has not been tested.

Tests still required: must-change teacher denied; no-permission teacher policy verified; school-scoped rows only; stale session after school/role/status change rejected; expired/revoked/inactive sessions rejected; month input edge cases.

Status: exact static review complete; first-login and explicit-permission gate gap confirmed in source; identity parity is a candidate; runtime NOT TESTED; no change made.


## 2026-11-02 — First-login caller inventory reconciliation

Read-only live catalog/source review completed for the teacher-web first-login gate caller matrix.

### Catalog inventory snapshot

The exact catalog query covered public-schema functions and overload signatures whose source text references `app_web_sessions` or one of the shared web permission/billing helpers:

- 185 public function signatures in the query's source-pattern scope.
- 100 signatures directly reference `app_web_sessions` and one or more shared permission/billing helpers.
- 10 signatures call a shared helper but do not directly reference `app_web_sessions` in their own source.
- 64 signatures directly reference `app_web_sessions` but do not match one of the selected helper names.
- 13 signatures contain the literal text `must_change_password`; text presence alone is not proof of enforcement.
- 24 signatures contain parent/mobile-related words in source; this is only a lexical hint, NOT a session-class classification.

These are query-specific counts and must not be combined with earlier 175/102/60 snapshots that used different filters.

### Direct-session/no-helper candidate reconciliation

After excluding the previously reviewed authentication/session, admin, AI, Chat, Telegram, settings, and monthly-summary function names, the exact query returned only six signatures:

- `_billing_session(text)` and `_billing_admin_session(text)`: shared helper definitions, already reviewed.
- `rpc_add_subject(...)` and `rpc_add_term(...)`: previously exact-reviewed admin-only academic catalog mutations.
- `rpc_get_chat_messages(...)` and `rpc_send_chat_message(...)`: previously exact-reviewed legacy Staff Chat functions.

Therefore, this particular exclusion-based query produced no additional unreviewed business RPC names. It does NOT prove every historical 60-candidate list member is runtime-safe, nor replace a complete all-overload call-graph review.

### Parent/mobile boundary clarification

The 24 parent/mobile keyword matches are not evidence that those functions accept parent tokens. Exact definitions were checked for the ambiguous cases:

- `rpc_get_student_parent_link_status(p_session_token, p_token, p_student_id)` requires exactly one of the two token types. Its teacher-web branch validates `app_web_sessions` + active teacher + school/role parity and calls `private.web_has_student_permission`. Its parent/mobile branch independently validates a linked `app_sessions` token against teacher, school, Telegram ID, active status and linked state; it does not call the teacher permission helper. A first-login gate placed inside the shared teacher helper would therefore affect the teacher-web branch, not the separate parent/mobile token branch. Runtime compatibility remains NOT TESTED.
- `rpc_parent_portal_event_create/delete`, `rpc_get_parent_comms`, `rpc_get_students`, `rpc_send_parent_comm`, and the parent-related student/admission/incident functions use teacher web session tokens and teacher permission helpers. Their parent-related names describe the data domain, not a parent-authentication mode.
- `rpc_get_my_data` has two public overloads. The two-argument overload joins teacher only by teacher_id; the three-argument overload joins teacher by teacher_id + school_id. Neither source contains a first-login gate. Both route student access through shared permission helpers, but the older overload's missing direct school/role parity remains a defense-in-depth candidate. Identity-change session revocation may mitigate stale sessions; runtime proof is NOT TESTED.

### Bootstrap and exception policy

Exact current live source for `rpc_web_bootstrap(text)` was re-read:

- It validates unexpired session, active teacher and teacher/session school + role parity.
- It does NOT check `teachers.must_change_password`.
- It returns teacher identity/profile, school config, all active school classes, assigned classes/subjects, computed permission list, admin flag and UI preferences.
- It refreshes the session expiry to 30 days.
- No minimal/restricted bootstrap branch was found in this definition.

This confirms the full-bootstrap disclosure/gate gap at source level. Required architecture remains: login, session verify, logout, password change and a minimum restricted bootstrap only; do not return full school/bootstrap context while the flag is true. Parent/mobile token flows must remain separately scoped and unaffected.

### Exact source clarifications

- `rpc_parent_portal_event_create/delete` are teacher-web management operations: they validate a teacher web session and then use `web_has_permission` for communication permissions.
- `rpc_get_students` validates teacher session parity, then `web_has_permission('students.view')`, and further limits non-admin teachers to assigned classes.
- `rpc_get_my_data` two-argument overload has weaker direct session/teacher parity than the three-argument overload; this is recorded as a candidate, not a confirmed cross-school leak.
- `rpc_add_subject` and `rpc_add_term` independently validate session/teacher school+role parity and admin/super_admin role, but neither checks `must_change_password` directly. They remain first-login gate gaps unless a future shared guard is added.
- Legacy `rpc_get_chat_messages` and `rpc_send_chat_message` validate session/teacher school+role parity and are school-scoped, but have no first-login check or explicit communication permission check; policy/rate-limit questions remain as recorded above.

Status: PUBLIC CALLER INVENTORY RECONCILED UNDER THE STATED SOURCE PATTERNS / FULL RUNTIME FIRST-LOGIN AND PARENT-MOBILE REGRESSION NOT TESTED / NO LIVE CHANGE.


## 2026-11-02 — First-login regression test design (not executed)

A security-focused test plan is now defined from the live source review. This is a test specification only; no tests were executed and no production objects were changed.

### Test environment and safety preconditions

- Run only against a disposable local/CI Supabase database or a dedicated non-production test project.
- Use deterministic fixtures with two schools (A/B), at least one admin and one ordinary teacher per school, and separate teacher-web and parent/mobile tokens.
- Ensure the test database is isolated from live project `rszgbryucqwmrdbsgwbb`; tests must fail closed if the target is production.
- Wrap DB assertions in rollback transactions where possible; never run destructive cleanup against shared/live data.
- Record schema/migration baseline and test fixture IDs; do not place real student/parent data or raw session tokens in CI logs.
- Do not create a test that assumes a parent token is equivalent to a teacher web token.

### First-login test matrix

| ID | Fixture / action | Expected result |
|---|---|---|
| FL-01 | Teacher web login for account with `must_change_password=true` | Login succeeds only as restricted authentication; response includes the flag; no business payload is returned |
| FL-02 | Session verify for same teacher | Session is valid for password-change flow and still reports the flag; verify must not silently grant business access |
| FL-03 | Call `rpc_web_bootstrap` while flag is true | Restricted allowlisted response only; no school config, class roster, assigned subjects, permission list, or admin flag |
| FL-04 | Call representative read RPCs (student roster, attendance, homework, daily report, parent communications, health, billing, monthly summary) | Denied with stable `password_change_required` response before reading business data |
| FL-05 | Call representative write/admin RPCs (student registration, attendance write, billing mutation, teacher management, `rpc_add_subject`, `rpc_add_term`) | Denied before mutation; assert no row/audit side effect |
| FL-06 | Call all 34 Chat RPC signatures with first-login teacher token | All teacher-web chat business operations denied; no message, membership, read-state or announcement side effect |
| FL-07 | Call AI preflight and confirmed execution paths | Preflight/execution denied while flag true; existing AI authorizer first-login check remains intact |
| FL-08 | Change password through `rpc_change_password` using the intended forced-reset path | Password accepted under existing reset semantics; flag cleared; `password_changed_at` updated |
| FL-09 | Reuse same session after successful password change | Normal bootstrap and permission-scoped business RPCs work; do not require an unnecessary second login unless policy explicitly requires it |
| FL-10 | Parent/mobile linked token calls parent-scoped status/data flow | Existing parent/mobile behavior remains unchanged; no teacher-web first-login gate is applied to parent token |
| FL-11 | Expired/revoked session or inactive teacher with flag true | Denied as invalid session; password-change exception must not revive invalid identity |
| FL-12 | School A first-login teacher submits School B IDs | Denied / not_found with no cross-school disclosure and no side effect |
| FL-13 | Teacher with flag false but no permission | Still denied by ordinary permission checks; password gate must not bypass permission registry |
| FL-14 | Teacher with flag true and elevated/admin role | Still restricted; admin/super_admin role must not bypass forced password change |

### RPC coverage requirements

- Do not rely only on representative endpoints. Generate the complete function-signature list from the live catalog and map each public teacher-web business RPC to one of: shared permission helper, direct session guard, AI authorizer, explicit auth/session exception, parent/mobile-only token, or unresolved.
- Cover every overload separately, especially both `rpc_get_my_data` overloads and all 34 `rpc_chat_%` signatures.
- For each mutation, assert both response and database state; a denial response with a committed side effect is a test failure.
- For each read, assert both response and returned row scope; an error code alone is not sufficient.
- Add parent/mobile contract assertions before introducing a guard in shared helpers.

### Bootstrap response contract

While `must_change_password=true`, allow only the minimum fields needed to complete the forced reset, e.g. `ok`, `auth_mode`, a non-sensitive teacher identifier if strictly required, `must_change_password`, and a narrow password-change capability indicator. Do not return school configuration, class lists, assignments, computed permissions, admin status, student data, or long-lived business-session refresh behavior. Final field list and session-expiry semantics require product/security review before implementation.

### Current execution status

- Test plan authored: YES.
- Test code added: NO.
- Local/CI database run: NOT TESTED.
- Live Supabase runtime test: NOT TESTED and must not be performed.
- First-login implementation: NOT STARTED.
- Parent/mobile regression: NOT TESTED.
- Production migration or deployment: NONE.

Next audit action: identify existing SQL/pgTAP/Playwright test harness and fixture conventions on the current repository branch, then map the matrix to runnable tests without changing application behavior.


## 2026-11-02 — Existing test harness discovery

Repository default-branch structure was inspected read-only after the test-plan draft.

### Existing harnesses confirmed

- `package.json` defines:
  - `npm test` = syntax + static unit tests + regression contracts.
  - `npm run test:e2e` = Playwright.
- `playwright.config.ts` targets `test/e2e`, uses local default base URL `http://localhost:5173`, 30-second test timeout, one retry, and retains trace on failure.
- `supabase/tests/` contains numbered SQL security checks `001`–`012`.
- `test/db/` contains disposable PostgreSQL runtime harnesses. Relevant existing files include:
  - `session_tenant_binding_runtime_test.sql`
  - `stale_web_session_invalidation_runtime_test.sql`
  - `rpc_session_identity_binding_runtime_test.sql`
  - `student_parent_link_status_runtime_test.sql`
  - `billing_session_identity_runtime_test.sql`
  - `ai_school_active_session_guard_runtime_test.sql`
  - `ai_execution_two_phase_authorization_runtime_test.sql`
- `test/security/` contains static Node contract tests, including `authorization-contract.test.js` and `security-contract.test.js`.
- `.github/workflows/test.yml` runs frontend tests plus isolated PostgreSQL runtime jobs. It includes session tenant/role binding, stale session invalidation, session identity reconciliation, RPC session identity binding, parent login rate-limit, health permission and AI two-phase authorization jobs.
- The isolated SQL harness pattern uses a disposable PostgreSQL service and `psql -v ON_ERROR_STOP=1 -f <test-file>`; some tests create separate databases to keep fixtures isolated.

### First-login test coverage gap

The current `test/db/` directory listing contains no dedicated first-login / `must_change_password` runtime test file. The reviewed existing security-contract tests do not contain a first-login contract assertion. The existing AI tests validate the AI-specific session/authorization contract, but do not replace a full teacher-web first-login gate test.

Therefore:
- Existing SQL runtime test infrastructure is available and reusable.
- Existing session/tenant regression coverage is useful baseline evidence, not proof of first-login enforcement.
- The FL-01–FL-14 matrix remains NOT TESTED.
- A future implementation PR should add an isolated DB runtime harness and a CI job, plus static contract assertions for the explicit exception allowlist and restricted bootstrap response.
- Before adding tests, inspect exact migration fixtures and avoid relying on a test-only helper that differs from production source; the test must apply the real migration/function definitions under test.

### CI evidence boundary

The workflow file's presence confirms configured test jobs only. It does not prove the current checkpoint commit passed. For checkpoint commit `f8a6b92d28d97ba6c7e8ffb29014baaaa2b5eaba`, the GitHub Actions workflow-run lookup returned no runs, and the combined commit status contained only Vercel `pending`. CI Green remains NOT VERIFIED.

Status: EXISTING TEST HARNESS IDENTIFIED / FIRST-LOGIN TEST FILE AND CI JOB NOT FOUND IN CURRENT DEFAULT-BRANCH TEST INVENTORY / NO TEST EXECUTED / NO CODE OR PRODUCTION CHANGE.


## 2026-11-02 — Migration-fixture and CI evidence follow-up

### Repository / PR state revalidated
- Checkpoint branch `docs/production-security-audit-checkpoint-20261101` still exists.
- Branch comparison: 15 commits ahead of `main`, 0 behind; base `main` remains `5d6fa5d3047bcd49ca3342c84fbf350faeabd917`.
- Current checkpoint commit at start of this batch: `8d48c51596d0296a6ac2fcab9299fc22d5564841`.
- Six unrelated Dependabot PRs remain open: #5, #6, #7, #8, #9, and #358. Do not create an audit PR until the one-PR-at-a-time constraint is resolved.
- Combined status for checkpoint commit reports Vercel `success`; GitHub Actions workflow-run lookup is empty. This is not evidence of GitHub Actions CI Green.

### Live migration baseline revalidated
- Read-only Supabase migration ledger still ends at `20261101131504` — `ai_action_registry_fail_closed`.
- Immediately preceding entries remain `20261101093316` and `20261101111851`.
- No migration was applied and no live data/schema was modified.

### Test fixture quality findings
- `test/db/stale_web_session_invalidation_runtime_test.sql` demonstrates the preferred pattern: create a disposable minimal schema/fixture, then include the actual migration with psql `\\ir ../../supabase/migrations/...`.
- `test/db/student_parent_link_status_runtime_test.sql` defines test-only stand-ins for `private.web_has_permission`, `private.web_has_student_class_permission`, and `private.web_has_student_permission`, then includes the actual RPC migration. It is useful for the parent-link RPC contract, but it does NOT prove the production shared permission helper's complete implementation or first-login behavior.
- `test/db/ai_execution_two_phase_authorization_runtime_test.sql` also defines a test-only `private.web_has_permission` stand-in and a test permission-grant table before including the AI migration. Its evidence is limited to the AI authorizer contract under that stubbed permission implementation.
- Therefore, any future first-login runtime test must load the real production helper definitions (or clearly separate and label tests that stub those helpers). A stubbed helper must never be presented as proof of first-login enforcement.
- The expected GitHub path `supabase/migrations/20260928230549_fix_first_time_teacher_password_change.sql` could not be fetched from `main` or the checkpoint branch using that exact filename. The live ledger contains version `20260928230549` with name `fix_first_time_teacher_password_change`; exact repository filename/path reconciliation remains unresolved. Do not assume the live migration source is present in the repository until its exact path is located.

### Next audit action
1. Locate the exact committed migration file(s) defining the password-change lifecycle, shared permission helpers, and `rpc_web_bootstrap`; reconcile repository filenames/content against the live migration ledger.
2. Determine whether the first-login test can include those exact migration files in dependency order without test-only helper substitutions.
3. Map FL-01–FL-14 to actual fixture functions and database-state assertions. Do not add test code or change application code until the implementation/test PR scope is explicitly authorized.
4. Recheck GitHub Actions status from a real workflow run before calling any CI Green.

Status: READ-ONLY AUDIT / FIXTURE GAP IDENTIFIED / EXACT FIRST-LOGIN MIGRATION FILE PATH UNRESOLVED / NO TEST EXECUTED / NO APPLICATION OR LIVE DATABASE CHANGE.


## 2026-11-02 — Exact first-login source mapping and live-definition confirmation

### Exact first-time password migration located
- The exact committed repository path is `supabase/migrations/20260929090000_fix_first_time_teacher_password_change.sql` (blob `3c34be5d702a0f4c17143a370ff6021412c15826`).
- The live migration ledger records the same migration name under version `20260928230549`, not the repository filename timestamp `20260929090000`. The migration-name/source mapping is now identified, but the timestamp discrepancy remains a repository-vs-live migration history reconciliation item. Do not rename or rewrite migration history during this audit.
- The committed migration only defines `public.rpc_change_password(text,text,text)`. It permits skipping old-password verification only when `must_change_password=true`, writes a new hash, clears the flag and stamps `password_changed_at`. It does not install a global first-login gate for business RPCs.

### Exact shared helper source located
- Repository source: `supabase/migrations/20260929071000_teacher_permission_engine.sql` (blob `947432b8f19d1b60e3314727bd7c55ec05e8c456`).
- Live `private.web_has_permission(text,text,text,bigint)` definition was read directly from the live catalog and matches the source's authorization pattern: valid non-expired web session, active teacher, exact teacher/session school and role parity, role permission, teacher override, and scope/assignment checks.
- Neither the live helper definition nor repository migration source checks `teachers.must_change_password`.
- The live `private.web_has_student_class_permission`, `private.web_has_student_permission`, and `private.web_has_health_student_permission` definitions were also read. None checks `must_change_password`. Student permission helper delegates to class permission; health helper independently validates session/teacher/school/role and health permission but omits the first-login flag.
- Therefore the shared authorization-helper gap is confirmed at live source level, not merely inferred from lexical search.

### Exact bootstrap source and live behavior confirmed
- Repository source: `supabase/migrations/20261006122628_sync_web_bootstrap_teacher_permissions.sql` (blob `b6ed35174d8d17d800819229d88700d4d58272ad`).
- Live `rpc_web_bootstrap(text)` was read directly from `pg_get_functiondef` and confirms it validates active teacher + session school/role parity, then reads and returns school identity/config, active classes, assigned classes/subjects, effective permissions, admin status, teacher identity/profile, and UI preferences.
- It does not select or check `must_change_password`, does not branch into restricted bootstrap, and refreshes the session to 30 days. This is a confirmed first-login full-bootstrap disclosure/gating gap at source level.
- Live `rpc_web_session_verify(text)` returns `must_change_password` but still refreshes the session to 30 days. This is consistent with a session-establishment/verification exception only if all subsequent business access is blocked; current shared helper definitions do not provide that block.
- Login RPCs return `must_change_password` with the session token. `rpc_change_password` is the intended reset exception. Do not treat parent/mobile token flows as teacher-web sessions.

### Important scope and evidence boundaries
- These are live catalog source inspections and repository source comparisons, not runtime exploit demonstrations.
- No real teacher account, password, session token, school data, or student data was used.
- No RPC was invoked with a real session token; no business data was read or modified.
- No SQL test harness was run and no new test file was added.
- Runtime behavior, client routing/bootstrapping sequence, and the exact full set of business RPCs reachable before the UI gate remain NOT TESTED.
- Migration timestamp drift requires a systematic migration-history reconciliation; do not infer a live schema regression from filename timestamp difference alone.

### Updated next action
1. Continue exact source-level inventory of all teacher-web business RPCs that do not route through the shared permission helpers (including legacy, billing, chat and admin endpoints); distinguish parent/mobile token endpoints.
2. Finish mapping every business endpoint to a gate path and identify any endpoint-specific first-login exception that is intentional.
3. Prepare a production-faithful disposable DB fixture using the exact source migrations and dependencies; only then run FL-01–FL-14. A test stub for permission helpers is insufficient to prove the global first-login gate.
4. Keep implementation separate; no code/test additions, live migration, PR, or merge without explicit authorization.

Status: SOURCE-LEVEL FIRST-LOGIN GAP CONFIRMED / EXACT MIGRATION SOURCE LOCATED / MIGRATION VERSION TIMESTAMP DRIFT FLAGGED / RUNTIME TEST NOT RUN / READ-ONLY.


## 2026-11-02 — Teacher-web RPC gate-path inventory expansion

### Scope and method
- Read-only catalog query against live project `rszgbryucqwmrdbsgwbb`; inspected function names, signatures, SECURITY DEFINER flags, function-definition text and references to teacher web sessions/shared helpers.
- This is an inventory and source-pattern classification, not an execution test. No business RPC was invoked with a real token; no student, parent or school business rows were read or modified.
- Counts below are query-specific signature counts. They overlap across endpoint families and must not be added into a single RPC total.

### Direct teacher-web-session endpoints without shared-helper references
The catalog query found the following groups. “No gate text” means the definition did not contain `must_change_password`; this is a static indicator, not proof of exploitability or runtime behavior.

| Group | Signatures | No direct first-login gate text | Interpretation |
|---|---:|---:|---|
| Admin/config | 18 | 15 | Direct role/session guards are present on many endpoints, but admin role is not a substitute for the first-login gate. Three definitions mention the flag in target-account creation/reset logic; that mention does not prove the caller is gated. |
| Chat / legacy Staff Chat | 34 | 34 | The direct/no-shared-helper teacher-web bucket contains 32 `rpc_chat_%` signatures plus the two legacy Staff Chat RPCs (`rpc_get_chat_messages`, `rpc_send_chat_message`), for 34 direct-session signatures. `rpc_chat_announcement_create` is in the shared-helper bucket; `rpc_chat_send` is a separate service_role-only signature and is not counted as a teacher-web-session endpoint. The complete Chat inventory remains 34 `rpc_chat_%` signatures: 32 direct-session, 1 shared-helper, and 1 service_role-only. |
| AI lifecycle helpers | 5 | 5 | Confirmation create/consume/cancel and execution reserve/complete are state-lifecycle helpers. Their missing direct gate is not equivalent to business execution bypass; the two `rpc_ai_execution_authorize` overloads are separately first-login-gated. |
| Auth/bootstrap | 10 | 2 | The two without gate text are `rpc_web_bootstrap` and `rpc_web_logout`. Logout is an intentional exception; bootstrap is a confirmed full-data bootstrap gap described above. |
| Other business | 3 | 3 | `rpc_get_monthly_summary`, `rpc_set_my_ui_prefs`, `rpc_set_teacher_photo`. These are teacher-web endpoints; their specific read/write scope and permission semantics differ. |
| Telegram | 3 | 3 | `rpc_telegram_connect_start/finish/disconnect`; lifecycle/session-binding gaps already recorded in Section 5. |

### Shared-helper caller inventory
The separate helper-call query found these public RPC signature groups:

| Shared helper | Caller signatures | Definitions with direct gate text | Key impact |
|---|---:|---:|---|
| `private.web_has_permission` | 74 | 2 | Broadest teacher-web permission path across modules, including Student, Attendance, Academics, Homework, Daily Reports, Communication, Admissions, Library, Transport and School Website. The two direct gate mentions correspond to AI authorization paths; they do not make the helper itself first-login-aware. |
| `private.web_has_student_permission` | 17 | 0 | Student-specific reads/writes, QR, transport and photo/link operations inherit the helper's missing first-login control where this helper is the only authorization gate. |
| `private.web_has_health_student_permission` | 6 | 0 | Health profile/visit/vaccination read and write paths inherit the health helper's missing first-login control. |
| `private.web_has_student_class_permission` | 3 | 0 | Includes `rpc_get_my_data` (one overload), `rpc_register_student`, and `rpc_update_student`; these inherit the class helper path. |
| `_billing_session` | 7 | 0 | Invoice, payment and fee-item business paths inherit the billing helper's missing first-login control. |
| `_billing_admin_session` | 3 | 0 | Fee-item admin mutations inherit the billing-admin helper's missing first-login control. |

These groups are overlapping by design (for example, some RPCs may call more than one helper). Do not sum them as unique functions. The shared helpers themselves were already inspected directly and confirmed not to check `teachers.must_change_password`.

### Endpoint-specific interpretation and priorities
1. **Highest-priority shared path:** the permission helper plus student/class/health and billing helpers. Any business RPC relying only on those helpers remains available to a valid first-login teacher unless it has an independent gate. This is a source-level gate-path gap, not a runtime exploit demonstration.
2. **Chat:** the 33 teacher-session Chat RPCs have direct session/school/role checks but no first-login check. The service_role-only `rpc_chat_send` is not part of the teacher-web token test set. Preserve the separate parent/mobile token boundary.
3. **Admin/config:** role checks do not satisfy forced password change. Admin/super_admin accounts must also be restricted until the first-login password change completes. The three flag mentions in teacher creation/reset definitions relate to target-account state and must not be misclassified as caller gating.
4. **AI lifecycle:** keep the distinction between helper state mutations and business execution. The 7-arg preflight and 10-arg execution authorization overloads have explicit first-login checks; helper create/consume/cancel/reserve/complete functions do not. Test whether lifecycle helper calls can cause state/audit abuse, but do not label them a business execution bypass without evidence.
5. **Monthly summary:** direct source filters by session school and month, but it does not use the shared permission helper or directly compare teacher school/role parity. First-login and explicit permission behavior remain gaps to test; cross-school disclosure is not confirmed because the query is filtered by session school.
6. **Telegram:** start/finish/disconnect have direct web-session references but omit the first-login gate and have the separate token replay/session-binding issues recorded in Section 5.
7. **UI preferences and teacher photo:** self-scoped operations still count as teacher-web business operations under the proposed forced-reset policy unless product/security explicitly allow a minimal subset. Their self-only scope is not a reason to assume the first-login policy should be bypassed.
8. **Bootstrap/logout:** logout remains an intentional exception. Full `rpc_web_bootstrap` is not a safe exception while the flag is true; a restricted response is required.

### Updated evidence boundary
- Exact live catalog definitions and helper references were queried; this expands static inventory coverage.
- No runtime exploit was demonstrated; no test code was added or run.
- The live database remains unchanged. No migration, Storage, Edge Function, n8n, application-code or production configuration change was made.
- First-login gate implementation remains NOT STARTED; FL-01–FL-14 remain NOT TESTED.
- CI Green remains NOT VERIFIED for the checkpoint branch; this batch did not create a PR or merge.

### Next audit actions
1. Build a complete per-signature gate-path ledger: shared helper, direct role/session guard, AI authorizer, intentional auth exception, parent/mobile-only token, or unresolved. Include every overload.
2. Exact-review the remaining admin/config and other-business endpoint bodies where only pattern inventory exists; verify whether any function has an independent caller gate hidden behind indirect helper calls.
3. Reconcile the full 34 Chat signatures against the exact catalog/grant inventory; then prepare disposable School A/School B first-login runtime coverage using real production helper definitions, not test-only stubs.
4. Keep the work read-only. Do not add code/tests, create a PR, deploy, migrate, publish n8n workflows or merge without explicit authorization.

Status: EXPANDED LIVE SOURCE INVENTORY / SHARED HELPER GAPS CONFIRMED / ENDPOINT-SPECIFIC RUNTIME TESTS NOT RUN / NO PRODUCTION CHANGE.


## 2026-11-02 — Per-signature gate-path ledger (catalog reconciliation)

### Method and classification rules
- Re-queried every public `rpc_%` function signature in the live catalog, including overloads, SECURITY DEFINER, EXECUTE grants, direct `app_web_sessions` / `app_sessions` references, helper call references and literal `must_change_password` text.
- Gate-path buckets below are mutually exclusive *classification labels* based on ordered pattern matching; they are not unique-risk counts and do not replace exact body review.
- A literal `must_change_password` mention is only a search indicator. For Admin create/reset functions it may describe the target teacher's flag, not a gate on the caller.

### Mutually exclusive signature buckets from the latest query

| Gate-path bucket | Signatures | Literal gate mentions | Anon EXECUTE | Authenticated EXECUTE |
|---|---:|---:|---:|---:|
| Shared `web_has_permission` helper (exclusive bucket) | 72 | 0 | 69 | 69 |
| Student helper | 17 | 0 | 15 | 15 |
| Health helper | 6 | 0 | 6 | 6 |
| Class helper | 3 | 0 | 2 | 2 |
| Billing helper | 7 | 0 | 7 | 7 |
| Billing-admin helper | 3 | 0 | 3 | 3 |
| Direct teacher-web session guard | 55 | 3 | 53 | 55 |
| AI execution authorization | 2 | 2 | 2 | 2 |
| AI lifecycle / registry | 6 | 0 | 6 | 6 |
| Auth/session exceptions | 9 | 8 | 8 | 8 |
| Bootstrap | 1 | 0 | 1 | 1 |
| Telegram lifecycle | 3 | 0 | 0 | 0 |
| Legacy/mobile session | 3 | 0 | 0 | 0 |
| Unclassified / public / service-only | 24 | 0 | 6 | 6 |

Counts are catalog signature counts, not unique function-name counts. Helper buckets are exclusive because the query assigns one label per signature; earlier overlapping helper searches returned different totals (e.g. direct `web_has_permission` text count 74). Do not compare or sum overlapping and exclusive counts as though they used the same method.

### Chat signature reconciliation — corrected
- Complete `rpc_chat_%` inventory: 34 signatures.
- 32 teacher-session signatures use direct `app_web_sessions` checks and have no literal first-login gate.
- `rpc_chat_announcement_create` uses the shared `web_has_permission` helper; that helper itself lacks the first-login check.
- `rpc_chat_send` is a separate service_role-only signature, not a teacher-web-session endpoint.
- Legacy Staff Chat adds two separate direct-session RPCs: `rpc_get_chat_messages` and `rpc_send_chat_message`.
- Therefore the direct teacher-web-session bucket for Chat + legacy Staff Chat is 34 signatures (32 + 2). The earlier checkpoint wording that included `rpc_chat_send` in that bucket was incorrect and is corrected in this commit.
- All 34 `rpc_chat_%` signatures have no literal `must_change_password` text, but the actual gate path differs as listed above.

### Interpretation and audit priorities
1. **Shared-helper paths:** the shared permission/student/health/class/billing helpers remain the broadest cross-module first-login gate gap. The proposed durable fix point should be a canonical teacher-web session authorization primitive, but implementation design must preserve the password-change exception and intentional login/logout/bootstrap behavior.
2. **Direct-session paths:** 55 signatures directly reference teacher web sessions. Three mention `must_change_password`; exact body review is required to distinguish target-account state from caller authorization. Existing review found those mentions in teacher creation/reset paths, not proof of caller gating.
3. **AI lifecycle:** latest catalog inventory is six signatures, not five: confirmation create/consume/cancel, execution reserve/complete, plus registry lookup. The two `rpc_ai_execution_authorize` overloads remain separately gated. Registry lookup and lifecycle helper behavior require body-level review and must not be mistaken for business execution.
4. **Auth/session:** nine auth/session signatures are classified as exceptions; eight contain the flag text. Logout intentionally does not require a password change and must remain callable. Login/session verification return the flag; password change is the intended reset path.
5. **Legacy/mobile:** three service_role-only functions reference `app_sessions`; keep these separate from teacher-web gating and test parent/mobile regression independently.
6. **Unclassified bucket:** 24 signatures require individual endpoint classification. It includes parent portal, public website, provisioning/maintenance and service-role operations; absence of a recognized pattern is not evidence of missing authorization. Verify grants and call paths before assigning risk.
7. **EXECUTE grants:** many session-token RPCs are executable by anon/authenticated intentionally because authorization is inside SECURITY DEFINER function bodies. Do not blanket revoke anon EXECUTE. Service-role-only endpoints must be validated against actual trusted caller boundaries.

### Evidence boundary and current state
- This is a live catalog/static source inventory only. No business RPC invocation, token replay, real student/parent row access, or mutation occurred.
- No runtime SQL harness was run; no new test files or application code were added.
- No live Supabase migration or configuration change occurred.
- FL-01–FL-14 runtime tests remain NOT TESTED; first-login implementation remains NOT STARTED.
- CI status must be checked against the latest checkpoint commit; a pending Vercel deployment or absent workflow run is not CI Green.

### Next
1. Exact-review all 55 direct-session signatures in module batches, first the Admin/config and Chat paths, separating caller authorization from target-account flag writes.
2. Exact-review all 24 unclassified signatures and identify parent/public/service-only contracts.
3. Reconcile migration timestamps and function overloads, then complete a full per-signature ledger with source file/migration origin and intended caller.
4. Only after source review, build a disposable DB fixture using the actual production helper definitions and run FL-01–FL-14, including School A/School B isolation and parent/mobile regression.
5. Continue read-only; no implementation, test addition, PR, migration, publish or merge without explicit authorization.

Status: PER-SIGNATURE CATALOG LEDGER EXPANDED / CHAT COUNTS CORRECTED / STATIC ONLY / RUNTIME NOT TESTED / NO PRODUCTION CHANGE.


## 2026-11-02 — Direct teacher-web session guard body review (selected edge cases)

### 55-signature direct-session cohort
- A second pass over the mutually exclusive ledger bucket identified 55 direct teacher-web session signatures (after excluding shared-helper callers, auth/session exceptions, AI, Telegram and bootstrap buckets).
- All 55 contain lexical references to session expiry and active teacher status.
- 54 contain a `school_id` reference and 53 contain a `role` reference. These are lexical presence counts only; they do not prove exact equality checks or caller/target binding.
- Three contain `must_change_password` text. Exact body reads confirm these are target-account operations, not caller first-login authorization:
  - `rpc_admin_create_teacher`: requires an existing same-school admin/super_admin session with expiry, active status, school and role parity; creates the target teacher with `must_change_password=true`.
  - `rpc_admin_create_teacher_v2`: same caller admin/school/session checks; creates target teacher with `must_change_password=true`.
  - `rpc_admin_reset_teacher_password`: same caller admin/school/session checks and same-school target restriction; sets target flag true and deletes the target teacher's web sessions. None of these caller paths checks the caller's own `must_change_password`.
- Therefore the three literal flag mentions must not be counted as first-login caller gates. The admin-role restriction remains necessary but does not replace forced-password-change enforcement.

### Two direct-session edge cases confirmed by exact live definitions
1. `rpc_get_monthly_summary(p_session_token,p_year_month)`
   - Validates token expiry and active teacher.
   - Joins teacher by teacher_id only; does not compare session school_id to teacher school_id or session role to teacher role.
   - Filters monthly_summary by the session's school_id and supplied/default month.
   - Does not check `must_change_password` or an explicit permission helper.
   - Source-level first-login and role/session-parity gaps confirmed. Cross-school data disclosure is not demonstrated; returned rows are filtered by session school_id.
2. `rpc_set_my_ui_prefs(p_session_token,p_patch)`
   - Validates token expiry and active teacher, then updates only the authenticated session teacher's own `ui_prefs`.
   - Does not compare session school_id/role with teacher school_id/role and does not check `must_change_password`.
   - Self-only write scope reduces impact, but the forced-password-change policy must explicitly decide whether even this preference mutation is denied before reset. Under the default fail-closed policy it should be blocked.

### What this does and does not establish
- The reviewed admin functions have sound-looking caller admin/school/role checks in the inspected definitions, but no caller first-login gate.
- The 55-signature lexical counts do not establish that all direct guards are equivalent. The monthly summary and UI preference functions are concrete examples where role/school parity differs.
- No runtime cross-school, first-login, privilege escalation or mutation test was run. No live RPC was invoked.
- No production changes or test files were made.

### Next review batch
- Continue exact body review of the remaining direct-session endpoints, prioritizing Chat, school configuration/branding, profile/photo and remaining Admin functions.
- Verify each function's caller teacher/session identity binding, school/role parity, explicit permission/admin checks, target-row scope, and first-login behavior independently.
- Then classify the 24 unclassified signatures and keep parent/public/service-role operations outside the teacher-web gate until their trusted caller contracts are proven.
