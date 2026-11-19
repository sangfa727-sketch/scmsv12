'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');

const settings = fs.readFileSync('js/15_settings.js', 'utf8');
const migration = fs.readFileSync('supabase/migrations/20261120110000_teacher_create_optional_email_and_role_alignment.sql', 'utf8');

test('Teacher creation keeps email optional end-to-end', () => {
  const create = settings.slice(settings.indexOf('window.doCreateTeacher = async function()'), settings.indexOf('// Regression contract: Teacher ID remains'));
  assert.match(create, /emailInput\?\.value\.trim\(\) \|\| null/);
  assert.match(create, /if \(!id \|\| !login \|\| !name \|\| !pw\)/);
  assert.doesNotMatch(create, /!email\s*\|\|/);
  assert.match(create, /p_email: email/);
  assert.match(create, /emailInput\.checkValidity\(\)/);
  assert.match(create, /const result = await _webRpc\('rpc_admin_create_teacher_v2'/);
  assert.match(create, /result\.ok !== true/);
  assert.match(create, /result\.ok !== true/);
  assert.match(create, /duplicate_login_name/);
  assert.match(migration, /CREATE UNIQUE INDEX IF NOT EXISTS teachers_teacher_id_lower_uq/);
  assert.match(migration, /v_email text := nullif\(lower\(trim\(coalesce\(p_email, ''\)\)\), ''\)/);
  assert.doesNotMatch(migration, /v_email\s*=\s*''\s+or/i);
});

test('Teacher creation remains session-bound, tenant-bound, and password-hashed', () => {
  assert.match(migration, /s\.session_token = p_session_token/);
  assert.match(migration, /s\.school_id = t\.school_id/);
  assert.match(migration, /s\.role = t\.role/);
  assert.match(migration, /t\.role IN \('admin', 'super_admin'\)/);
  assert.match(migration, /v_admin\.school_id/);
  assert.match(migration, /public\._scms_hash_password\(p_initial_pin\)/);
  assert.match(migration, /must_change_password, password_changed_at/);
});

test('Teacher creation role allowlist matches supported roles without super-admin escalation', () => {
  assert.match(migration, /'assistant_teacher', 'senior_teacher'/);
  assert.match(migration, /'school_coordinator', 'administrative_assistant'/);
  assert.match(migration, /p_role = 'admin' AND v_admin\.teacher_role <> 'super_admin'/);
  assert.match(settings, /role!=='super_admin'/);
});

test('Concurrent unique conflicts return safe duplicate error codes', () => {
  assert.match(migration, /WHEN unique_violation THEN/);
  assert.match(migration, /teachers_login_name_lower_uq/);
  assert.match(migration, /teachers_email_ci_unique_idx/);
  assert.match(migration, /duplicate_login_name/);
  assert.match(migration, /duplicate_email/);
  assert.match(migration, /teachers_teacher_id_lower_uq/);
});
