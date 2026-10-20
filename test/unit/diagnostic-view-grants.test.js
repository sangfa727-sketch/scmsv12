const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const ROOT = path.resolve(__dirname, '..', '..');
const migrationPath = 'supabase/migrations/20261020120000_revoke_public_diagnostic_view_grants.sql';
const runtimeTestPath = 'test/db/public_diagnostic_view_grants_runtime_test.sql';
const migration = fs.readFileSync(path.join(ROOT, migrationPath), 'utf8');
const runtimeTest = fs.readFileSync(path.join(ROOT, runtimeTestPath), 'utf8');

test('pgtap diagnostic view grant repair is narrowly scoped and repeatable', () => {
  for (const view of ['pg_all_foreign_keys', 'tap_funky']) {
    assert.ok(migration.includes(`to_regclass('public.${view}')`), `missing absent-object guard for ${view}`);
    assert.ok(migration.includes(`REVOKE ALL PRIVILEGES ON TABLE public.${view} FROM PUBLIC, anon, authenticated`), `missing browser grant revocation for ${view}`);
    assert.ok(migration.includes(`GRANT SELECT ON TABLE public.${view} TO service_role`), `service_role access not preserved for ${view}`);
  }
  assert.ok(migration.startsWith('BEGIN;'), 'migration must be transactional');
  assert.ok(migration.trimEnd().endsWith('COMMIT;'), 'migration must commit');
  assert.ok(migration.includes('END;\n$revoke_diagnostic_views$;'), 'PL/pgSQL DO block must terminate with END;');
  assert.doesNotMatch(migration, /ALTER EXTENSION|DROP EXTENSION|ALTER DEFAULT PRIVILEGES|DROP POLICY|TRUNCATE|DELETE FROM/i);
});

test('pgtap diagnostic grant repair does not target application views or RPCs', () => {
  assert.doesNotMatch(migration, /v_students_full|v_today_attendance|CREATE OR REPLACE FUNCTION|REVOKE EXECUTE/i);
});

test('diagnostic-view PostgreSQL runtime harness tracks the migration filename and asserts least privilege', () => {
  assert.ok(runtimeTest.includes(`\\ir ../../${migrationPath}`), 'runtime harness must include the current migration path');
  assert.ok(!runtimeTest.includes('20261016150000_revoke_public_diagnostic_view_grants.sql'), 'runtime harness must not refer to the pre-reconciliation filename');
  assert.ok(runtimeTest.includes("ARRAY['anon', 'authenticated']"), 'runtime harness must test both browser roles');
  assert.ok(runtimeTest.includes("ARRAY['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER']"), 'runtime harness must test every table privilege');
  assert.ok(runtimeTest.includes("has_table_privilege('service_role', 'public.pg_all_foreign_keys', 'SELECT')"), 'trusted service_role SELECT must remain available');
  assert.ok(runtimeTest.includes('-- Re-run to prove idempotence.'));
});
