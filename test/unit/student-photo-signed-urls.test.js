const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');

const endpoint = fs.readFileSync('supabase/functions/student-photo-signed-urls/index.ts', 'utf8');
const migration = fs.readFileSync('supabase/migrations/20261017110000_authorize_student_photo_reads.sql', 'utf8');
const responseMigration = fs.readFileSync('supabase/migrations/20261218120000_minimize_photo_rpc_responses.sql', 'utf8');
const disableNativeMigration = fs.readFileSync('supabase/migrations/20261017182335_disable_native_twa_and_telegram_entrypoints.sql', 'utf8');
const api = fs.readFileSync('js/02C_api_students.js', 'utf8');
const boot = fs.readFileSync('js/14_app.js', 'utf8');
const parent = fs.readFileSync('parent.html', 'utf8');
const avatars = fs.readFileSync('js/03_utils.js', 'utf8');
const studentUi = fs.readFileSync('js/04_students.js', 'utf8');

test('signed photo endpoint is POST-only, bounded, and limits batch size', () => {
  assert.match(endpoint, /"Cache-Control": "private, no-store"/);
  assert.match(endpoint, /req\.method !== "POST"/);
  assert.match(endpoint, /32 \* 1024/);
  assert.match(endpoint, /studentIds\.length > 100/);
  assert.match(endpoint, /body\.student_ids/);
});

test('signed photo endpoint rejects valid JSON values that are not request objects', () => {
  assert.match(endpoint, /const parsed: unknown = JSON\.parse\(raw\)/);
  assert.match(endpoint, /!parsed \|\| typeof parsed !== "object" \|\| Array\.isArray\(parsed\)/);
  assert.match(endpoint, /return json\(\{ error: "Invalid JSON body" \}, 400\)/);
});

test('signed photo endpoint calls the service-only authorization RPC for every requested ID', () => {
  assert.match(endpoint, /rpc_authorize_student_photo_read/);
  assert.match(endpoint, /for \(const studentId of studentIds\)/);
  assert.match(endpoint, /authorization\.object_path/);
  assert.match(endpoint, /expiresIn: 300/);
  assert.match(endpoint, /path\.startsWith\(schoolPrefix\)/);
  assert.match(endpoint, /path\.includes\("\.\."\)/);
  assert.match(endpoint, /path\.includes\(String\.fromCharCode\(92\)\)/,
    'single backslashes must be rejected in authorized object paths');
});

test('authorization RPC supports parent-owned student only and validates staff tenant/permissions', () => {
  assert.match(migration, /ps\.student_id = p_student_id/);
  assert.match(migration, /ps\.expires_at > now\(\)/);
  assert.match(migration, /ws\.expires_at > now\(\)/);
  assert.match(migration, /s\.school_id = v_web\.school_id/);
  assert.match(migration, /private\.web_has_student_permission\(p_session_token, 'students\.view', p_student_id\) IS NOT TRUE/);
  assert.match(migration, /a\.status = 'linked'/);
  assert.match(migration, /coalesce\(lower\(v_native\.role\), ''\) NOT IN \('teacher', 'senior_teacher', 'assistant_teacher'\)/);
  assert.match(migration, /coalesce\(lower\(v_native\.role\), ''\) NOT IN \(\s*'admin', 'super_admin', 'school_coordinator', 'administrative_assistant', 'principal', 'ht'/);
  assert.match(migration, /'principal', 'ht'/);
  assert.match(migration, /a\.teacher_id = v_native\.teacher_id/);
  assert.match(migration, /a\.class_name = trim\(v_student\.class\)/);
  assert.match(migration, /a\.is_active = true/);
  assert.match(migration, /GRANT EXECUTE ON FUNCTION public\.rpc_authorize_student_photo_read\(text, text\)\s+TO service_role/);
  assert.match(migration, /REVOKE ALL ON FUNCTION public\.rpc_authorize_student_photo_read\(text, text\)\s+FROM PUBLIC, anon, authenticated/);
  assert.match(migration, /storage\/v1\/object\/public\/student-photos/);
  assert.match(migration, /position\('\.\.' in v_path\)/);
});


test('native/TWA and Telegram browser entry points are disabled while web and parent photo paths remain', () => {
  assert.match(disableNativeMigration, /p\.proname LIKE 'rpc_app_%'/);
  assert.match(disableNativeMigration, /rpc_telegram_connect_start/);
  assert.match(disableNativeMigration, /rpc_telegram_connect_finish/);
  assert.match(disableNativeMigration, /rpc_telegram_disconnect/);
  assert.match(disableNativeMigration, /REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated/);
  assert.match(disableNativeMigration, /app_web_sessions ws/);
  assert.match(disableNativeMigration, /parent_sessions ps/);
  assert.match(disableNativeMigration, /private\.web_has_student_permission\(p_session_token, 'students\.view', p_student_id\) IS NOT TRUE/);
  assert.match(disableNativeMigration, /private\.web_has_student_permission\(\s*p_session_token, 'students\.edit', p_student_id\s*\) IS NOT TRUE/);
  assert.doesNotMatch(disableNativeMigration, /FROM public\.app_sessions a/);
  assert.doesNotMatch(disableNativeMigration, /v_native/);
});

test('staff and native bootstrap photo data are resolved through the signed URL endpoint', () => {
  assert.match(api, /functions\/v1\/student-photo-signed-urls/);
  assert.match(api, /API\.signStudentPhotoUrls\(rows \|\| \[\]\)/);
  assert.match(api, /s\.photo_url = result\.photos\[s\.student_id\] \|\| null/);
  assert.match(boot, /API\.signStudentPhotoUrls\(window\.APP\.students\)/);
});

test('Parent Portal resolves only its linked student photo and fails closed on signing errors', () => {
  assert.match(parent, /functions\/v1\/student-photo-signed-urls/);
  assert.match(parent, /student_ids: \[student\.student_id\]/);
  assert.match(parent, /student\.photo_url = null/);
  assert.match(parent, /avatar\(\{ \.\.\.student, photo_url: null \}\)/,
    'pre-authentication QR login must not load the long-lived public photo URL');
});

test('avatar renderer consumes the resolved URL on the student object without adding a public URL fallback', () => {
  assert.match(avatars, /if \(s && s\.photo_url\)/);
  assert.match(avatars, /src="\$\{esc\(s\.photo_url\)\}"/);
  assert.doesNotMatch(avatars, /storage\/v1\/object\/public\/student-photos/);
});

test('newly uploaded student photos are replaced with short-lived signed URLs before rendering', () => {
  assert.match(studentUi, /API\.signStudentPhotoUrls/);
  assert.match(studentUi, /signedStudent\?\.photo_url \|\| null/);
});

test('cached student roster refreshes expiring signed photo URLs without refetching the full list', () => {
  const loader = fs.readFileSync('js/02M_data_loader.js', 'utf8');
  assert.match(loader, /Signed URLs expire/);
  assert.match(loader, /API\.signStudentPhotoUrls\(cached\)/);
  assert.match(loader, /cache\.set\(key, refreshed\)/);
});


test('single-student detail RPC resolves photo URLs through the same tenant-authorized signer', () => {
  assert.match(api, /async getStudentById\(studentId\) \{[\s\S]*?rpc_get_student_by_id[\s\S]*?API\.signStudentPhotoUrls\(\[result\.student\]\)/);
  assert.match(api, /student: student \|\| \{ \.\.\.result\.student, photo_url: null \}/);
});

test('single-student detail fails closed and preserves non-photo RPC fields when signing fails', () => {
  const detail = api.slice(api.indexOf('async getStudentById(studentId)'), api.indexOf('async getOrCreateStudentQr', api.indexOf('async getStudentById(studentId)')));
  assert.match(detail, /return \{[\s\S]*?\.\.\.result,[\s\S]*?student: \{[\s\S]*?\.\.\.result\.student,[\s\S]*?photo_url: null/);
  assert.match(detail, /photo_source_available: !!\(result\.student\.photo_source_available \|\| result\.student\.photo_url\)/);
});


test('student read and write RPCs return photo availability only, never raw object URLs', () => {
  assert.match(responseMigration, /photo_source_available/);
  assert.doesNotMatch(responseMigration, /'photo_url',\s*v_row\.photo_url/);
  assert.doesNotMatch(responseMigration, /'photo_url',\s*x\.photo_url/);
  assert.match(responseMigration, /x\.photo_url IS NOT NULL/);
  assert.match(responseMigration, /v_row\.photo_url IS NOT NULL/);
});


test('photo response RPCs preserve teacher assigned-class authorization', () => {
  const single = responseMigration.slice(
    responseMigration.indexOf('CREATE OR REPLACE FUNCTION public.rpc_get_student_by_id'),
    responseMigration.indexOf('CREATE OR REPLACE FUNCTION public.rpc_get_students')
  );
  const roster = responseMigration.slice(
    responseMigration.indexOf('CREATE OR REPLACE FUNCTION public.rpc_get_students'),
    responseMigration.indexOf('create or replace function public.rpc_set_student_photo')
  );
  assert.match(single, /private\.web_has_student_permission\(\s*p_session_token,\s*'students\.view',\s*p_student_id\s*\) IS NOT TRUE/);
  assert.match(roster, /SELECT\s+s\.school_id,\s*s\.teacher_id,\s*s\.role|SELECT\s+s\.teacher_id,\s*s\.school_id,\s*s\.role/i);
  assert.match(roster, /teacher_class_assignments a/);
  assert.match(roster, /a\.teacher_id = v_sess\.teacher_id/);
  assert.match(roster, /a\.class_name = trim\(x\.class\)/);
  assert.match(roster, /a\.is_active = true/);
  const photoWrite = responseMigration.slice(
    responseMigration.indexOf('create or replace function public.rpc_set_student_photo'),
    responseMigration.indexOf('CREATE OR REPLACE FUNCTION public.rpc_get_admissions')
  );
  assert.match(photoWrite, /private\.web_has_student_permission\([\s\S]*?'students\.edit',[\s\S]*?p_student_id\s*\) is not true/i);
  assert.doesNotMatch(photoWrite, /private\.web_has_permission\([\s\S]*?'students\.edit',[\s\S]*?null,[\s\S]*?null/i);
});
