import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const migration = readFileSync(
  new URL('../../supabase/migrations/20261119194303_fix_email_signup_login_name.sql', import.meta.url),
  'utf8'
);

test('email signup populates required login_name in invite and new-school paths', () => {
  const teacherInserts = migration.match(/INSERT INTO public\.teachers[\s\S]*?;/gi) || [];
  assert.equal(teacherInserts.length, 2, 'expected exactly the invite and new-school teacher inserts');
  for (const insert of teacherInserts) {
    assert.match(insert, /\(teacher_id,\s*login_name,\s*teacher_name,/i);
    assert.match(insert, /VALUES\s*\(\s*v_teacher_id,\s*v_teacher_id,/i);
  }
});

test('email signup returns login_name for both registration paths', () => {
  const loginNameResponses = migration.match(/'login_name',\s*v_teacher_id/gi) || [];
  assert.equal(loginNameResponses.length, 2);
});

test('email signup preserves security-definer search path and does not weaken NOT NULL', () => {
  assert.match(migration, /SECURITY DEFINER/i);
  assert.match(migration, /SET search_path TO 'public', 'extensions', 'pg_temp'/i);
  assert.doesNotMatch(migration, /ALTER\s+COLUMN\s+login_name\s+DROP\s+NOT\s+NULL/i);
});
