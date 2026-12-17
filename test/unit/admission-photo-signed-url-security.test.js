const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');

const endpoint = fs.readFileSync('supabase/functions/admission-photo-signed-urls/index.ts', 'utf8');
const migration = fs.readFileSync('supabase/migrations/20261018130000_authorize_admission_photo_reads.sql', 'utf8');
const api = fs.readFileSync('js/02G_api_admissions.js', 'utf8');
const responseMigration = fs.readFileSync('supabase/migrations/20261218120000_minimize_photo_rpc_responses.sql', 'utf8');

test('Admissions signed URL endpoint is POST-only, bounded, and limits request batches', () => {
  assert.match(endpoint, /"Cache-Control": "private, no-store"/);
  assert.match(endpoint, /req\.method !== "POST"/);
  assert.match(endpoint, /async function readRequestBodyBounded/);
  assert.match(endpoint, /readRequestBodyBounded\(req, 32 \* 1024\)/);
  assert.match(endpoint, /raw === null/);
  assert.match(endpoint, /32 \* 1024/);
  assert.match(endpoint, /admissionIds\.length > 100/);
  assert.match(endpoint, /body\.admission_ids/);
});

test('Admissions photo reads use a service-only authorization RPC and short-lived signed URLs', () => {
  assert.match(endpoint, /rpc_authorize_admission_photo_read/);
  assert.match(endpoint, /p_session_token: sessionToken/);
  assert.match(endpoint, /p_admission_id: admissionId/);
  assert.match(endpoint, /expiresIn: 300/);
  assert.match(endpoint, /path\.startsWith\(newPrefix\)/);
  assert.match(endpoint, /path\.startsWith\(legacyPrefix\)/);
  assert.match(migration, /private\.web_has_permission\([\s\S]*?'admissions\.view'/);
  assert.match(migration, /a\.school_id = v_school_id/);
  assert.match(migration, /ws\.expires_at > now\(\)/);
  assert.match(migration, /REVOKE ALL ON FUNCTION public\.rpc_authorize_admission_photo_read\(text, bigint\)[\s\S]*?FROM PUBLIC, anon, authenticated/);
  assert.match(migration, /GRANT EXECUTE ON FUNCTION public\.rpc_authorize_admission_photo_read\(text, bigint\)[\s\S]*?TO service_role/);
});

test('Admissions list and detail replace public object URLs with signed URLs or null', () => {
  assert.match(api, /functions\/v1\/admission-photo-signed-urls/);
  assert.match(api, /API\.signAdmissionPhotoUrls\(res\.rows \|\| \[\]\)/);
  assert.match(api, /API\.signAdmissionPhotoUrls\(\[res\.admission\]\)/);
  assert.match(api, /applicant_photo_url = result\.photos\[String\(row\.id\)\] \|\| null/);
  assert.match(api, /for \(let offset = 0; offset < photoRows\.length; offset \+= 100\)/);
  assert.match(api, /admission_ids: batch\.map\(row => String\(row\.id\)\)/);
  assert.match(api, /row\.applicant_photo_url = null/);
});

test('Admissions photo signing fails closed when the signed-URL Edge Function is missing', () => {
  assert.match(api, /resp\.status === 404/);
  assert.match(api, /function not found/);
  assert.match(api, /function does not exist/);
  assert.match(api, /if \(endpointMissing\) \{\s*batch\.forEach\(row => \{ row\.applicant_photo_url = null; \}\);\s*continue;\s*\}/);
  assert.match(api, /Never fall back to the stored public object URL/);
  assert.doesNotMatch(api, /if \(endpointMissing\) continue/);
});


test('admission RPC responses omit raw applicant photo URLs and expose only a presence flag', () => {
  assert.match(responseMigration, /applicant_photo_available/);
  assert.doesNotMatch(responseMigration, /'applicant_photo_url',\s*v_row\.applicant_photo_url/);
  assert.doesNotMatch(responseMigration, /'admission',\s*to_jsonb\(v_row\)/);
  assert.match(api, /row\?\.applicant_photo_available/);
});


test('photo response migration binds every staff RPC session to teacher tenant and role', () => {
  const joins = [...responseMigration.matchAll(/join public\.teachers t\s+on t\.teacher_id = s\.teacher_id([\s\S]{0,160}?)(?=where s\.session_token)/gi)];
  assert.equal(joins.length, 11, 'expected every staff RPC session join to be covered');
  for (const join of joins) {
    assert.match(join[1], /and t\.school_id = s\.school_id/i);
    assert.match(join[1], /and t\.role = s\.role/i);
  }
});


test('admission conversion keeps the final write tenant-scoped', () => {
  const conversion = responseMigration.slice(
    responseMigration.indexOf('CREATE OR REPLACE FUNCTION public.rpc_convert_admission_to_student'),
    responseMigration.indexOf('CREATE OR REPLACE FUNCTION public.rpc_parent_google_login')
  );
  assert.match(conversion, /UPDATE public\.admissions[\s\S]*?WHERE id = p_id\s+AND school_id = v_sess\.school_id\s+RETURNING \* INTO v_adm/);
});
