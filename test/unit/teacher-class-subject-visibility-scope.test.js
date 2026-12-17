const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');

const migration = fs.readFileSync(
  'supabase/migrations/20261218100000_teacher_class_subject_visibility_scope.sql',
  'utf8'
);

test('bootstrap class list is restricted to active class assignments for teacher-like roles', () => {
  assert.match(migration, /rpc_web_bootstrap/);
  assert.match(migration, /v_sess\.role in \('teacher', 'senior_teacher', 'assistant_teacher'\)/);
  assert.match(migration, /public\.teacher_class_assignments a[\s\S]*a\.teacher_id = v_sess\.teacher_id[\s\S]*a\.class_name = trim\(s\.class\)[\s\S]*a\.is_active = true/);
});

test('administrative roles retain school-wide class and subject catalogs', () => {
  assert.equal(
    (migration.match(/'admin', 'super_admin', 'school_coordinator', 'administrative_assistant'/g) || []).length,
    2
  );
});

test('teacher subject catalog is restricted to active subject assignments', () => {
  assert.match(migration, /rpc_get_subjects/);
  assert.match(migration, /public\.teacher_subject_assignments a[\s\S]*a\.teacher_id = v_sess\.teacher_id[\s\S]*a\.subject_id = subject_row\.id[\s\S]*a\.is_active = true/);
  assert.match(migration, /FROM public\.subjects AS subject_row/);
});

test('migration fails closed if the live function definition does not match the expected contract', () => {
  assert.match(migration, /rpc_web_bootstrap class visibility marker not found; refusing unsafe rewrite/);
  assert.match(migration, /rpc_get_subjects visibility marker not found; refusing unsafe rewrite/);
  assert.match(migration, /IF position\(v_new IN v_def\) = 0/);
});

test('migration is idempotent and does not mutate school data or assignments', () => {
  assert.equal((migration.match(/EXECUTE v_def/g) || []).length, 2);
  assert.doesNotMatch(migration, /\b(insert into|update public\.|delete from public\.)/i);
  assert.doesNotMatch(migration, /grant execute|revoke all/i);
});
