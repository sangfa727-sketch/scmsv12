const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const ROOT = path.resolve(__dirname, '..', '..');
// Reuse the already-existing forward-only migration instead of adding a
// second migration with the same grants and a later timestamp.
const migration = fs.readFileSync(
  path.join(ROOT, 'supabase/migrations/20261016150000_revoke_public_diagnostic_view_grants.sql'),
  'utf8'
);

test('pgtap diagnostic view grant repair is narrowly scoped and repeatable', () => {
  for (const view of ['pg_all_foreign_keys', 'tap_funky']) {
    assert.ok(migration.includes(`to_regclass('public.${view}')`), `missing absent-object guard for ${view}`);
    assert.ok(migration.includes(`REVOKE ALL PRIVILEGES ON TABLE public.${view} FROM PUBLIC, anon, authenticated`), `missing browser grant revocation for ${view}`);
    assert.ok(migration.includes(`GRANT SELECT ON TABLE public.${view} TO service_role`), `service_role access not preserved for ${view}`);
  }
  assert.match(migration, /^BEGIN;/m);
  assert.match(migration, /^COMMIT;/m);
  assert.doesNotMatch(migration, /ALTER EXTENSION|DROP EXTENSION|ALTER DEFAULT PRIVILEGES|DROP POLICY|TRUNCATE|DELETE FROM/i);
});

test('pgtap diagnostic grant repair does not target application views or RPCs', () => {
  assert.doesNotMatch(migration, /v_students_full|v_today_attendance|CREATE OR REPLACE FUNCTION|REVOKE EXECUTE/i);
});
