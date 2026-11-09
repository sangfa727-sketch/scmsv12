# SCMS v12 — Module / Page Inventory Snapshot

- Snapshot: 2026-11-10 04:36:46 Asia/Yangon
- Source commit: `5d6fa5d3047bcd49ca3342c84fbf350faeabd917` (`main`)
- Method: Git tree inventory + static page/module mapping. This is an inventory baseline, **not** a claim that every button/action has passed runtime testing.

## Repository inventory

| Asset class | Count |
|---|---:|
| Tracked paths in Git tree | 505 |
| HTML pages | 5 |
| JavaScript files | 189 |
| CSS files | 9 |
| Supabase migration SQL files | 180 |
| `test/` JS/TS/SQL files | 139 |
| `supabase/tests/` SQL files | 12 |
| API wrapper modules (`js/02A–02M`) | 13 |
| Main feature/page modules (numbered UI modules) | 34 |

## HTML entry points

- `index.html`
- `parent.html`
- `school-website/admission.html`
- `school-website/create.html`
- `school-website/index.html`

## Main staff application page containers

The `index.html` shell contains 18 page containers:

- `page-dashboard`
- `page-leave`
- `page-students`
- `page-attend`
- `page-daily`
- `page-hw`
- `page-grades`
- `page-billing`
- `page-admissions`
- `page-library`
- `page-transport`
- `page-parents`
- `page-incidents`
- `page-timetable`
- `page-insights`
- `page-summary`
- `page-more`
- `page-chat`

## API wrapper modules

- `js/02A_api_core.js` — NOT TESTED as a complete module; individual call paths are tracked separately.
- `js/02B_api_auth.js` — NOT TESTED as a complete module; individual call paths are tracked separately.
- `js/02C_api_students.js` — NOT TESTED as a complete module; individual call paths are tracked separately.
- `js/02D_api_attendance.js` — NOT TESTED as a complete module; individual call paths are tracked separately.
- `js/02E_api_academics.js` — NOT TESTED as a complete module; individual call paths are tracked separately.
- `js/02F_api_billing.js` — NOT TESTED as a complete module; individual call paths are tracked separately.
- `js/02G_api_admissions.js` — NOT TESTED as a complete module; individual call paths are tracked separately.
- `js/02H_api_communication.js` — NOT TESTED as a complete module; individual call paths are tracked separately.
- `js/02I_api_resources.js` — NOT TESTED as a complete module; individual call paths are tracked separately.
- `js/02J_api_transport.js` — NOT TESTED as a complete module; individual call paths are tracked separately.
- `js/02K_api_health.js` — NOT TESTED as a complete module; individual call paths are tracked separately.
- `js/02L_api_chat.js` — NOT TESTED as a complete module; individual call paths are tracked separately.
- `js/02M_data_loader.js` — NOT TESTED as a complete module; individual call paths are tracked separately.

## Feature / page modules

- `js/00_landing.js`
- `js/03_utils.js`
- `js/04_students.js`
- `js/05_attendance.js`
- `js/06_daily.js`
- `js/07_homework.js`
- `js/08_comms.js`
- `js/09_incidents.js`
- `js/10_timetable.js`
- `js/11_summary.js`
- `js/12_more.js`
- `js/13_register.js`
- `js/14_app.js`
- `js/15_settings.js`
- `js/16_chat.js`
- `js/16_chat_department.js`
- `js/16_chat_grade.js`
- `js/16_chat_groups.js`
- `js/17_sidebar.js`
- `js/18_help.js`
- `js/18_insights.js`
- `js/19_google_auth.js`
- `js/20_grades.js`
- `js/21_billing.js`
- `js/22_admissions.js`
- `js/23_health.js`
- `js/24_library.js`
- `js/25_transport.js`
- `js/26_branding.js`
- `js/27_dashboard.js`
- `js/28_leave_requests.js`
- `js/29_teacher_access.js`
- `js/30_theme.js`
- `js/31_premium_selects.js`

## Existing canonical module coverage ledger

The following section is copied from the checkpoint branch's `docs/testing/SCMS_TEST_MATRIX.md`. Its statuses remain the previous recorded baseline; this snapshot does not upgrade them to PASS.

## Module coverage ledger

Every module needs positive, negative, permission, persistence, and regression cases where applicable. **UI PARTIAL means only that the shell exists in the HTML or a selected mocked UI flow was tested; it does not mean all controls or live integrations were verified.**

| Module | UI | Functional | Integration | Security | Regression |
|---|---|---|---|---|---|
| Dashboard | PARTIAL — shell assertion | NOT TESTED | NOT TESTED | NOT TESTED | PARTIAL — shell assertion only |
| Students / Registration / Profiles | PARTIAL — shell assertion | NOT TESTED | NOT TESTED | NOT TESTED | PARTIAL — shell assertion only |
| Attendance | PARTIAL — shell assertion | NOT TESTED | NOT TESTED | NOT TESTED | PARTIAL — shell assertion only |
| Academics / Timetable / Results | PARTIAL — selected shell assertions | NOT TESTED | NOT TESTED | NOT TESTED | PARTIAL — shell assertion only |
| Homework / Daily Reports | PARTIAL — shell assertion | NOT TESTED | NOT TESTED | NOT TESTED | PARTIAL — shell assertion only |
| Communication / Staff Chat | PARTIAL — mocked All Staff, Direct Chat, Announcements, Inquiry, Groups, Departments, AI preview flows | PARTIAL — mocked UI/API-call assertions only | NOT TESTED against live backend | NOT TESTED as a complete matrix | PARTIAL — selected Playwright flows |
| Billing | PARTIAL — shell assertion | NOT TESTED | NOT TESTED | NOT TESTED | PARTIAL — shell assertion only |
| Admissions | PARTIAL — shell assertion | NOT TESTED | NOT TESTED | NOT TESTED | PARTIAL — shell assertion only |
| Library | PARTIAL — shell assertion | NOT TESTED | NOT TESTED | NOT TESTED | PARTIAL — shell assertion only |
| Transport | PARTIAL — shell assertion | NOT TESTED | NOT TESTED | NOT TESTED | PARTIAL — shell assertion only |
| Health | NOT TESTED | NOT TESTED | NOT TESTED | NOT TESTED | NOT TESTED |
| School Website / Public RLS | PARTIAL | PARTIAL | PARTIAL — isolated PostgreSQL RLS harness | PARTIAL — RLS harness only | PARTIAL |
| Developer Control Center / AI actions | NOT TESTED | NOT TESTED | NOT TESTED | NOT TESTED | NOT TESTED |


## This run's focused static trace

| Area | Status | Evidence boundary |
|---|---|---|
| Library manual UI → API wrappers → RPC names | PARTIAL | Manual wrappers and AI catalog use the same Library RPCs; no authenticated E2E. |
| AI Library `get_books` formatter | PARTIAL | Current Production code contains count/list handling; no live webhook execution evidence. |
| Staff Chat AI history scope | PARTIAL | n8n filters verified school + teacher after the school-scoped history RPC; PR #360 proposes a teacher-scoped RPC. |
| Student photo display | PARTIAL | Staff and Parent Portal call signed-URL endpoint; the bucket remains public. |
| Admissions photo display | PARTIAL | API wrapper calls admission signed-URL endpoint; no E2E. |
| Telegram login/connect controls | FAIL — STATIC CONTRACT MISMATCH | Frontend calls service-role-only RPCs using the anon key; see living checkpoint. |
| Public admission form | NOT ENABLED | API-base meta is empty and the Edge Function is not deployed; intended disabled behavior. |
| DCC UI | NOT FOUND IN MAIN HTML INVENTORY | Design docs and persistence tests exist; no DCC application page was found in the HTML entry points. |

## Coverage statement

- File inventory is established for this commit.
- Per-button/control/action enumeration and full handler → RPC → DB → UI trace are **PARTIAL**.
- No authenticated Production E2E was run.
- Supabase has no Development branches returned by the current branch-list query; do not use Production data for destructive tests.
- Do not report a global coverage percentage until every page control, handler, RPC, and role/action test has a stable denominator.
