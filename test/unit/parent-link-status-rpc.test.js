const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const ROOT = path.resolve(__dirname, '..', '..');
const migration = fs.readFileSync(path.join(ROOT, 'supabase/migrations/20261018160000_secure_student_parent_link_status_rpc.sql'), 'utf8');
const api = fs.readFileSync(path.join(ROOT, 'js/02C_api_students.js'), 'utf8');

test('parent link status RPC requires exactly one session and scopes web sessions by permission', () => {
  assert.match(migration, /CREATE OR REPLACE FUNCTION public\.rpc_get_student_parent_link_status\(/);
  assert.match(migration, /\(nullif\(trim\(p_session_token\), ''\) IS NOT NULL\)\s*=\s*\(nullif\(trim\(p_token\), ''\) IS NOT NULL\)/);
  assert.match(migration, /private\.web_has_student_permission\([\s\S]*?'students\.view'[\s\S]*?\) IS NOT TRUE/);
  assert.match(migration, /s\.expires_at > now\(\)/);
});

test('parent link status RPC scopes native sessions by school and class assignment', () => {
  assert.match(migration, /a\.status = 'linked'/);
  assert.match(migration, /t\.school_id = a\.school_id/);
  assert.match(migration, /st\.school_id = v_sess\.school_id/);
  assert.match(migration, /a\.class_name = trim\(v_student\.class\)/);
  assert.match(migration, /a\.is_active = true/);
  assert.match(migration, /REVOKE ALL ON FUNCTION public\.rpc_get_student_parent_link_status\(text, text, text\) FROM PUBLIC/);
  assert.match(migration, /GRANT EXECUTE ON FUNCTION public\.rpc_get_student_parent_link_status\(text, text, text\) TO anon, authenticated/);
});

test('student UI does not directly read parent link fields from public.students', () => {
  const start = api.indexOf('  async checkParentLink(studentId) {');
  const end = api.indexOf('\n  },', start);
  assert.ok(start >= 0 && end > start, 'checkParentLink method must exist');
  const method = api.slice(start, end);
  assert.match(method, /rpc_get_student_parent_link_status/);
  assert.match(method, /_webRpc\(/);
  assert.match(method, /_nativeStudentRpc\(/);
  assert.doesNotMatch(method, /\/rest\/v1\/students/);
});
