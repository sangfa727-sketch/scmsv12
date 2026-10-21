const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');

const source = fs.readFileSync('supabase/functions/upload-school-asset/index.ts', 'utf8');
const authorizationMigration = fs.readFileSync('supabase/migrations/20261014136000_secure_student_photo_upload.sql', 'utf8');
const rolloutScript = fs.readFileSync('scripts/rollouts/enforce_student_photo_upload_endpoint.sql', 'utf8');
const api = fs.readFileSync('js/02C_api_students.js', 'utf8');
const admissionsApi = fs.readFileSync('js/02G_api_admissions.js', 'utf8');
const admissionsPage = fs.readFileSync('js/22_admissions.js', 'utf8');
const admissionAuthorizationMigration = fs.readFileSync('supabase/migrations/20261018110000_harden_admission_photo_upload.sql', 'utf8');
const runtimeTest = fs.readFileSync('test/db/non_ai_tenant_crud_security_runtime_test.sql', 'utf8');

test('upload rejects oversized multipart bodies before parsing FormData', () => {
  assert.match(source, /async function readRequestBodyBounded\(req: Request, maxBytes: number\)/);
  assert.match(source, /const maxRequestBytes = 5 \* 1024 \* 1024 \+ 128 \* 1024/);
  assert.match(source, /return json\(\{ error: "Request body too large" \}, 413\)/);
  const boundedRead = source.indexOf('const requestBytes = await readRequestBodyBounded');
  const parseForm = source.indexOf('const form = await formRequest.formData()');
  assert.ok(boundedRead >= 0 && parseForm > boundedRead,
    'request body must be bounded before multipart parsing');
});

test('school asset upload accepts only active web sessions bound to the current school and role', () => {
  assert.match(source, /rest\/v1\/app_web_sessions/);
  assert.match(source, /session\.expires_at/);
  assert.match(source, /String\(teacher\.status \|\| ""\)\.toLowerCase\(\) !== "active"/);
  assert.match(source, /teacher\.school_id !== session\.school_id/);
  assert.match(source, /teacher\.role !== session\.role/);
  assert.doesNotMatch(source, /rest\/v1\/app_sessions/);
  assert.doesNotMatch(source, /sessionKind|telegram_id/);
  assert.match(source, /schools\[0\]\.status \|\| ""\)\.toLowerCase\(\) !== "active"/);
});

test('school asset upload verifies image signatures, not only client MIME', () => {
  assert.match(source, /function matchesImageSignature\(type: string, bytes: Uint8Array\)/);
  assert.match(source, /bytes\[0\] === 0xff && bytes\[1\] === 0xd8 && bytes\[2\] === 0xff/);
  assert.match(source, /bytes\[0\] === 0x89 && bytes\[1\] === 0x50 && bytes\[2\] === 0x4e && bytes\[3\] === 0x47/);
  assert.match(source, /String\.fromCharCode\(\.\.\.bytes\.slice\(0, 4\)\) === "RIFF"/);
  assert.match(source, /String\.fromCharCode\(\.\.\.bytes\.slice\(8, 12\)\) === "WEBP"/);
  assert.match(source, /Image content does not match its declared type/);
});

test('upload endpoint applies bucket-specific size caps and retains role restrictions', () => {
  assert.match(source, /const maxBytes = \(kind === "student" \|\| kind === "admission"\) \? 3 \* 1024 \* 1024 : 5 \* 1024 \* 1024/);
  assert.match(source, /file\.size > maxBytes/);
  assert.match(source, /kind === "logo" \|\| kind === "cover"/);
  assert.match(source, /!\["admin", "super_admin"\]\.includes\(session\.role\)/);
  assert.match(source, /session\.expires_at/);
});

test('student photo upload is authorized for the same school and student before storage write', () => {
  assert.match(source, /rpc_authorize_student_photo_upload/);
  assert.match(source, /authorization\.school_id !== session\.school_id/);
  assert.match(source, /authorization\.student_id !== studentId/);
  assert.match(source, /const bucket = \(kind === "student" \|\| kind === "admission"\) \? "student-photos" : "school-assets"/);
  assert.match(authorizationMigration, /private\.web_has_student_permission/);
  assert.match(authorizationMigration, /web_has_student_permission\([\s\S]*?\) IS NOT TRUE/);
  assert.match(rolloutScript, /DROP POLICY IF EXISTS "anon upload student photos" ON storage\.objects/);
  assert.doesNotMatch(rolloutScript, /DROP POLICY IF EXISTS "public read student photos" ON storage\.objects/);
  assert.match(rolloutScript, /Keep public read temporarily for compatibility/);
  assert.match(authorizationMigration, /GRANT EXECUTE ON FUNCTION public\.rpc_authorize_student_photo_upload\(text, text\)\s+TO service_role/);
});

test('gated rollout runtime assertion removes anonymous upload only and preserves public read', () => {
  assert.match(runtimeTest, /policyname\s*=\s*'anon upload student photos'[\s\S]*?gated student-photo rollout left legacy anonymous upload enabled/);
  assert.match(runtimeTest, /policyname\s*=\s*'public read student photos'[\s\S]*?gated student-photo rollout removed public-read compatibility prematurely/);
});

test('browser student-photo flow uses the trusted Edge Function, not direct anonymous Storage writes', () => {
  assert.match(api, /functions\/v1\/upload-school-asset/);
  assert.match(api, /form\.append\('session_token', sessionToken\)/);
  assert.match(api, /form\.append\('student_id', studentId\)/);
  assert.match(api, /window\.getSavedSession\?\.\(\)\?\.token/);
  assert.doesNotMatch(api, /storage\/v1\/object\/student-photos/);
});

test('admission photo upload uses server-side permission and tenant authorization', () => {
  assert.match(source, /rpc_authorize_admission_photo_upload/);
  assert.match(source, /authorization\.school_id !== session\.school_id/);
  assert.match(source, /String\(authorization\.admission_id\) !== admissionId/);
  assert.match(source, /admissions\/\$\{admissionId\}/);
  assert.match(admissionAuthorizationMigration, /private\.web_has_permission\(p_session_token, 'admissions\.manage', NULL, NULL\) IS NOT TRUE/);
  assert.match(admissionAuthorizationMigration, /a\.id = p_admission_id AND a\.school_id = v_school_id/);
  assert.match(admissionAuthorizationMigration, /ws\.expires_at > now\(\)/);
  assert.match(admissionAuthorizationMigration, /t\.school_id = ws\.school_id/);
  assert.match(admissionAuthorizationMigration, /t\.role = ws\.role/);
  assert.match(admissionAuthorizationMigration, /lower\(t\.status\) = 'active'/);
  assert.match(admissionAuthorizationMigration, /lower\(sc\.status\) = 'active'/);
  assert.match(admissionAuthorizationMigration, /REVOKE ALL ON FUNCTION public\.rpc_authorize_admission_photo_upload\(text, bigint\) FROM PUBLIC, anon, authenticated/);
  assert.match(admissionAuthorizationMigration, /GRANT EXECUTE ON FUNCTION public\.rpc_authorize_admission_photo_upload\(text, bigint\) TO service_role/);
  assert.match(admissionsApi, /functions\/v1\/upload-school-asset/);
  assert.match(admissionsApi, /'apikey': SCMS_CONFIG\.SUPABASE_ANON/);
  assert.match(admissionsApi, /'Authorization': 'Bearer ' \+ SCMS_CONFIG\.SUPABASE_ANON/);
  assert.match(admissionsApi, /form\.append\('admission_id', String\(admissionId\)\)/);
  assert.doesNotMatch(admissionsApi, /storage\/v1\/object\/student-photos/);
});

test('Admissions photo failures are not overwritten by generic success toasts', () => {
  assert.match(admissionsPage, /let admissionPhotoFailed = false;[\s\S]*?admissionPhotoFailed = true;[\s\S]*?if \(!admissionPhotoFailed\) showToast\(t\('adm\.added'\)\)/);
  assert.match(admissionsPage, /admissionPhotoFailed = true;[\s\S]*?if \(!admissionPhotoFailed\) showToast\(t\('adm\.saved'\)\)/);
  assert.match(admissionsPage, /else if \(_admRemovePhotoRequested\) \{[\s\S]*?catch \(photoErr\) \{[\s\S]*?admissionPhotoFailed = true;[\s\S]*?adm\.savedPhotoFail/);
});

test('student and admission photos are not marked publicly cacheable while branding assets retain long-lived caching', () => {
  assert.ok(source.includes("Upload responses include personal-photo object identifiers"));
  assert.match(source, /"Cache-Control": "private, no-store"/);
  assert.match(source, /const cacheControl = \(kind === "student" \|\| kind === "admission"\)\s*\? "private, no-store"\s*:\s*"public, max-age=31536000, immutable"/);
  assert.match(source, /"Cache-Control": cacheControl/);
  assert.match(source, /const bucket = \(kind === "student" \|\| kind === "admission"\) \? "student-photos" : "school-assets"/);
  assert.match(source, /This is defense in depth; bucket privacy is a/);
});

test('admission photo signing fails closed when the signed-URL endpoint is missing', () => {
  assert.match(admissionsApi, /const endpointMissing = resp\.status === 404/);
  assert.match(admissionsApi, /if \(endpointMissing\) \{\s*batch\.forEach\(row => \{ row\.applicant_photo_url = null; \}\);\s*continue;\s*\}/);
  assert.doesNotMatch(admissionsApi, /if \(endpointMissing\) continue;/);
  assert.match(admissionsApi, /Never fall back to the stored public object URL/);
});
