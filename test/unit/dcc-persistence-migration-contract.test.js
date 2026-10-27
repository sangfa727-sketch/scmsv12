'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const migrationPath = path.join(
  __dirname,
  '../../supabase/migrations/20261027160000_dcc_sandbox_persistence_foundation.sql'
);
const sql = fs.readFileSync(migrationPath, 'utf8').toLowerCase();

test('DCC persistence is isolated in a private schema', () => {
  assert.match(sql, /create schema if not exists dcc_private/);
  assert.match(sql, /revoke all on schema dcc_private from public, anon, authenticated/);
  assert.match(sql, /grant usage on schema dcc_private to service_role/);
  assert.match(sql, /alter table dcc_private\.operator_grants enable row level security/);
  assert.match(sql, /alter table dcc_private\.approvals enable row level security/);
  assert.match(sql, /alter table dcc_private\.audit_events enable row level security/);
  assert.match(sql, /alter table dcc_private\.idempotency_records enable row level security/);
  assert.match(sql, /revoke all on all tables in schema dcc_private from public, anon, authenticated/);
});

test('operator records require explicit state, scope, and bounded capabilities', () => {
  assert.match(sql, /auth_user_id uuid not null unique references auth\.users\(id\)/);
  assert.match(sql, /status in \('pending', 'active', 'disabled', 'revoked'\)/);
  assert.match(sql, /scope_type in \('platform', 'schools'\)/);
  assert.match(sql, /capabilities text\[\] not null default '\{\}'/);
  assert.match(sql, /check \(\(scope_type = 'platform' and cardinality\(school_ids\) = 0\)/);
});

test('approvals bind exact action, target, intent, requester, independent approver, and expiry', () => {
  assert.match(sql, /action_id text not null/);
  assert.match(sql, /target_id text not null/);
  assert.match(sql, /intent_sha256 text not null check \(intent_sha256 ~ '\^\[0-9a-f\]\{64\}\$'\)/);
  assert.match(sql, /requested_by uuid not null references dcc_private\.operator_grants/);
  assert.match(sql, /approved_by uuid references dcc_private\.operator_grants/);
  assert.match(sql, /check \(approved_by is null or approved_by <> requested_by\)/);
  assert.match(sql, /check \(expires_at > requested_at\)/);
  assert.match(sql, /consumed_at timestamptz/);
});

test('audit events are redacted metadata and guarded against mutation', () => {
  assert.match(sql, /redacted_metadata jsonb not null default '\{\}'::jsonb/);
  assert.match(sql, /create or replace function dcc_private\.reject_audit_mutation/);
  assert.match(sql, /before update or delete on dcc_private\.audit_events/);
  assert.match(sql, /dcc_audit_events_are_append_only/);
});

test('idempotency reservations enforce uniqueness and terminal state consistency', () => {
  assert.match(sql, /unique \(operator_user_id, action_id, idempotency_key\)/);
  assert.match(sql, /state in \('reserved', 'succeeded', 'failed'\)/);
  assert.match(sql, /check \(\(state = 'reserved' and completed_at is null\)/);
  assert.match(sql, /intent_sha256 text not null/);
});

test('migration does not provision an operator or enable executable actions', () => {
  assert.match(sql, /do not apply to production until the separate release gate is approved/);
  assert.doesNotMatch(sql, /insert into dcc_private\.operator_grants/);
  assert.doesNotMatch(sql, /update .*developer_action_registry.*set .*enabled\s*=\s*true/);
  assert.doesNotMatch(sql, /create policy .* using \(true\)/);
});
