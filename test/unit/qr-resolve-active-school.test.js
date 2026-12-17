const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');

const migration = fs.readFileSync(
  'supabase/migrations/20261217190000_qr_resolve_active_school_guard.sql',
  'utf8'
);
const parent = fs.readFileSync('parent.html', 'utf8');

test('public QR resolution requires an active school and active student', () => {
  assert.match(migration, /JOIN public\.schools sc[\s\S]*?sc\.school_id = st\.school_id[\s\S]*?lower\(btrim\(sc\.status\)\) = 'active'/);
  assert.match(migration, /st\.status = 'Active'/);
  assert.match(migration, /st\.qr_token = p_qr_token/);
  assert.match(migration, /'invalid_or_inactive'/);
});

test('pre-authentication QR response does not disclose the public student photo URL', () => {
  assert.doesNotMatch(migration, /st\.photo_url|v_row\.photo_url|'photo_url'/);
  assert.match(migration, /'student_id', v_row\.student_id/);
  assert.match(migration, /'name_en', v_row\.name_en/);
  assert.match(migration, /'class', v_row\.class/);
  assert.match(parent, /avatar\(\{ \.\.\.student, photo_url: null \}\)/);
});

test('Parent Portal still resolves the linked student photo only after authentication', () => {
  assert.match(parent, /rpc\('rpc_qr_resolve', \{ p_qr_token: qrtoken \}\)/);
  assert.match(parent, /rpc\('rpc_parent_get_dashboard', \{ p_session_token: sessionToken \}\)/);
  assert.match(parent, /functions\/v1\/student-photo-signed-urls/);
  assert.match(parent, /student_ids: \[student\.student_id\]/);
});
