const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');

const sql = fs.readFileSync(
  'supabase/migrations/20261031135501_ai_two_phase_authorization_contract.sql',
  'utf8'
);

test('migration contains one clean preflight and execution overload without duplicated SQL fragments', () => {
  assert.equal((sql.match(/create or replace function public\\.rpc_ai_execution_authorize\\(/g) || []).length, 2);
  assert.equal((sql.match(/notify pgrst, 'reload schema';/g) || []).length, 1);
  assert.ok(sql.trimEnd().endsWith("notify pgrst, 'reload schema';"));
  assert.ok(sql.includes("!~ '^-?[0-9]+
});

test('preflight remains the exact seven-argument compatibility signature', () => {
  assert.match(sql, /rpc_ai_execution_authorize\(\s*p_session_token text,\s*p_action text,\s*p_rpc text,\s*p_permission_key text,\s*p_class_name text default null,\s*p_subject_id bigint default null,\s*p_confirmed boolean default false\s*\)/);
  assert.match(sql, /p_confirmed is true[\s\S]*?'confirmation_proof_required'/);
});

test('preflight checks permission before returning confirmation-required phase', () => {
  const permissionCheck = sql.indexOf('if not private.web_has_permission(');
  const confirmationPhase = sql.indexOf("'execution_ready',not v_contract.confirmation_required");
  assert.ok(permissionCheck > 0 && confirmationPhase > permissionCheck);
  assert.match(sql, /'execution_ready',not v_contract\.confirmation_required/);
  assert.match(sql, /'permission_denied'/);
});

test('execution overload requires proof fields with no defaults', () => {
  assert.match(sql, /p_confirmed boolean,\s*p_confirmation_id text,\s*p_action_digest text,\s*p_execution_idempotency_key text\s*\) returns jsonb/);
  assert.match(sql, /p_action_digest !~ '\^\[a-fA-F0-9\]\{64\}\$'/);
  assert.match(sql, /'confirmation_execution_proof_missing'/);
});

test('execution binds confirmation to session, teacher, school, action, RPC and risk', () => {
  for (const fragment of [
    'v_confirmation.session_id <> v_session_id',
    'v_confirmation.teacher_id <> v_sess.teacher_id',
    'v_confirmation.school_id <> v_sess.school_id',
    'v_confirmation.action <> p_action',
    'v_confirmation.resolved_rpc <> p_rpc',
    'v_confirmation.risk_class <> v_contract.risk',
    'v_confirmation.action_digest <> trim(p_action_digest)',
    'v_confirmation.consumed_at is null',
    'v_confirmation.cancelled_at is not null',
    'v_confirmation.expires_at <= now()'
  ]) assert.ok(sql.includes(fragment), 'missing proof binding: ' + fragment);
});

test('execution scope is compared against the immutable stored confirmation payload', () => {
  assert.match(sql, /resolved_args -> '__scms_execution_scope'/);
  assert.match(sql, /v_stored_class_name is distinct from nullif\(trim\(p_class_name\),''\)/);
  assert.match(sql, /v_stored_subject_id is distinct from p_subject_id/);
  assert.match(sql, /confirmation_scope_invalid/);
});

test('a consumed confirmation can claim execution authorization only once', () => {
  assert.match(sql, /add column if not exists execution_authorized_at timestamptz/);
  assert.match(sql, /v_confirmation\.execution_authorized_at is not null/);
  assert.match(sql, /set execution_authorized_at=now\(\)/);
  assert.match(sql, /'confirmation_already_authorized'/);
  assert.match(sql, /'confirmation_authorization_conflict'/);
});

test('execution authorization retry is bound to one deterministic idempotency key', () => {
  assert.match(sql, /add column if not exists execution_idempotency_key text/);
  assert.match(sql, /v_expected_execution_key := 'ai_confirm_'/);
  assert.match(sql, /execution_idempotency_binding_mismatch/);
  assert.match(sql, /v_confirmation\.execution_idempotency_key is distinct from trim\(p_execution_idempotency_key\)/);
  assert.match(sql, /execution_authorization_replayed/);
  assert.match(sql, /rpc_ai_execution_authorize\(text,text,text,text,text,bigint,boolean,text,text,text\)/);
});

test('same-key authorization replay is not blocked by confirmation expiry', () => {
  assert.match(sql, /if v_confirmation\.execution_authorized_at is not null then[\s\S]*?v_authorization_replay := true;[\s\S]*?elsif v_confirmation\.expires_at <= now\(\) then/);
});

test('current permission is rechecked after consumed confirmation validation', () => {
  const confirmationLock = sql.indexOf('for update;');
  const permissionCheck = sql.lastIndexOf('if not private.web_has_permission(');
  assert.ok(confirmationLock > 0 && permissionCheck > confirmationLock);
  assert.match(sql, /'execution_ready',true/);
  assert.match(sql, /'confirmation_consumed',true/);
});

test('PostgREST overloads are explicit and privileges remain restricted', () => {
  assert.match(sql, /rpc_ai_execution_authorize\(text,text,text,text,text,bigint,boolean\)/);
  assert.match(sql, /rpc_ai_execution_authorize\(text,text,text,text,text,bigint,boolean,text,text,text\)/);
  assert.match(sql, /revoke all on function public\.rpc_ai_execution_authorize\(text,text,text,text,text,bigint,boolean,text,text,text\) from public,anon,authenticated/);
  assert.match(sql, /grant execute on function public\.rpc_ai_execution_authorize\(text,text,text,text,text,bigint,boolean,text,text,text\) to anon,authenticated/);
  assert.match(sql, /notify pgrst, 'reload schema'/);
});
"), 'stored subject IDs must be validated as integer strings');
  assert.ok(!sql.includes('^-[0-9]+'), 'malformed subject ID regex fragments must not remain');
});

test('preflight remains the exact seven-argument compatibility signature', () => {
  assert.match(sql, /rpc_ai_execution_authorize\(\s*p_session_token text,\s*p_action text,\s*p_rpc text,\s*p_permission_key text,\s*p_class_name text default null,\s*p_subject_id bigint default null,\s*p_confirmed boolean default false\s*\)/);
  assert.match(sql, /p_confirmed is true[\s\S]*?'confirmation_proof_required'/);
});

test('preflight checks permission before returning confirmation-required phase', () => {
  const permissionCheck = sql.indexOf('if not private.web_has_permission(');
  const confirmationPhase = sql.indexOf("'execution_ready',not v_contract.confirmation_required");
  assert.ok(permissionCheck > 0 && confirmationPhase > permissionCheck);
  assert.match(sql, /'execution_ready',not v_contract\.confirmation_required/);
  assert.match(sql, /'permission_denied'/);
});

test('execution overload requires proof fields with no defaults', () => {
  assert.match(sql, /p_confirmed boolean,\s*p_confirmation_id text,\s*p_action_digest text,\s*p_execution_idempotency_key text\s*\) returns jsonb/);
  assert.match(sql, /p_action_digest !~ '\^\[a-fA-F0-9\]\{64\}\$'/);
  assert.match(sql, /'confirmation_execution_proof_missing'/);
});

test('execution binds confirmation to session, teacher, school, action, RPC and risk', () => {
  for (const fragment of [
    'v_confirmation.session_id <> v_session_id',
    'v_confirmation.teacher_id <> v_sess.teacher_id',
    'v_confirmation.school_id <> v_sess.school_id',
    'v_confirmation.action <> p_action',
    'v_confirmation.resolved_rpc <> p_rpc',
    'v_confirmation.risk_class <> v_contract.risk',
    'v_confirmation.action_digest <> trim(p_action_digest)',
    'v_confirmation.consumed_at is null',
    'v_confirmation.cancelled_at is not null',
    'v_confirmation.expires_at <= now()'
  ]) assert.ok(sql.includes(fragment), 'missing proof binding: ' + fragment);
});

test('execution scope is compared against the immutable stored confirmation payload', () => {
  assert.match(sql, /resolved_args -> '__scms_execution_scope'/);
  assert.match(sql, /v_stored_class_name is distinct from nullif\(trim\(p_class_name\),''\)/);
  assert.match(sql, /v_stored_subject_id is distinct from p_subject_id/);
  assert.match(sql, /confirmation_scope_invalid/);
});

test('a consumed confirmation can claim execution authorization only once', () => {
  assert.match(sql, /add column if not exists execution_authorized_at timestamptz/);
  assert.match(sql, /v_confirmation\.execution_authorized_at is not null/);
  assert.match(sql, /set execution_authorized_at=now\(\)/);
  assert.match(sql, /'confirmation_already_authorized'/);
  assert.match(sql, /'confirmation_authorization_conflict'/);
});

test('execution authorization retry is bound to one deterministic idempotency key', () => {
  assert.match(sql, /add column if not exists execution_idempotency_key text/);
  assert.match(sql, /v_expected_execution_key := 'ai_confirm_'/);
  assert.match(sql, /execution_idempotency_binding_mismatch/);
  assert.match(sql, /v_confirmation\.execution_idempotency_key is distinct from trim\(p_execution_idempotency_key\)/);
  assert.match(sql, /execution_authorization_replayed/);
  assert.match(sql, /rpc_ai_execution_authorize\(text,text,text,text,text,bigint,boolean,text,text,text\)/);
});

test('same-key authorization replay is not blocked by confirmation expiry', () => {
  assert.match(sql, /if v_confirmation\.execution_authorized_at is not null then[\s\S]*?v_authorization_replay := true;[\s\S]*?elsif v_confirmation\.expires_at <= now\(\) then/);
});

test('current permission is rechecked after consumed confirmation validation', () => {
  const confirmationLock = sql.indexOf('for update;');
  const permissionCheck = sql.lastIndexOf('if not private.web_has_permission(');
  assert.ok(confirmationLock > 0 && permissionCheck > confirmationLock);
  assert.match(sql, /'execution_ready',true/);
  assert.match(sql, /'confirmation_consumed',true/);
});

test('PostgREST overloads are explicit and privileges remain restricted', () => {
  assert.match(sql, /rpc_ai_execution_authorize\(text,text,text,text,text,bigint,boolean\)/);
  assert.match(sql, /rpc_ai_execution_authorize\(text,text,text,text,text,bigint,boolean,text,text,text\)/);
  assert.match(sql, /revoke all on function public\.rpc_ai_execution_authorize\(text,text,text,text,text,bigint,boolean,text,text,text\) from public,anon,authenticated/);
  assert.match(sql, /grant execute on function public\.rpc_ai_execution_authorize\(text,text,text,text,text,bigint,boolean,text,text,text\) to anon,authenticated/);
  assert.match(sql, /notify pgrst, 'reload schema'/);
});
