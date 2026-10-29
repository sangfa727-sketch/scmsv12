const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const migrationPath = path.join(
  __dirname,
  '..',
  '..',
  'supabase',
  'migrations',
  '20261029180000_ai_execution_completion_terminal_guard.sql'
);
const sql = fs.readFileSync(migrationPath, 'utf8');

test('AI execution completion only transitions reserved rows', () => {
  const match = sql.match(/create or replace function public\.rpc_ai_execution_complete\([\s\S]*?\$function\$;/i);
  assert.ok(match, 'completion function definition must exist');
  const fn = match[0];

  assert.match(fn, /and\s+status\s*=\s*'reserved'/i,
    'completion UPDATE must atomically require reserved status');
  assert.match(fn, /returning\s+\*\s+into\s+v_row/i,
    'successful transition must return the updated row');
});

test('duplicate completion replays stored terminal result without replacing it', () => {
  const match = sql.match(/create or replace function public\.rpc_ai_execution_complete\([\s\S]*?\$function\$;/i);
  assert.ok(match, 'completion function definition must exist');
  const fn = match[0];

  assert.match(fn, /if\s+v_row\.status\s+in\s*\('completed',\s*'failed'\)\s+then/i,
    'terminal states must be handled as replay');
  assert.match(fn, /'status',\s*'replayed'/i,
    'duplicate completion must be identified as replay');
  assert.match(fn, /'terminal_status',\s*v_row\.status/i,
    'replay must preserve the original terminal status');
  assert.match(fn, /'result',\s*v_row\.result/i,
    'replay must return the stored result, not the new request result');
});

test('completion replay lookup remains bound to session, school, and teacher', () => {
  const match = sql.match(/create or replace function public\.rpc_ai_execution_complete\([\s\S]*?\$function\$;/i);
  assert.ok(match, 'completion function definition must exist');
  const fn = match[0];

  assert.match(fn, /where\s+idempotency_key\s*=\s*trim\(p_idempotency_key\)[\s\S]*?and\s+session_id\s*=\s*v_sess\.session_id[\s\S]*?and\s+school_id\s*=\s*v_sess\.school_id[\s\S]*?and\s+teacher_id\s*=\s*v_sess\.teacher_id/i,
    'completion update/read must bind the idempotency key to authenticated identity');
  assert.match(fn, /'idempotency_not_found'/i,
    'missing or cross-identity idempotency records must fail closed');
});
