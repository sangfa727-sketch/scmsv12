\set ON_ERROR_STOP on

-- Disposable PostgreSQL CI database only. This harness never connects to Supabase.
DO $roles$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
    CREATE ROLE anon NOLOGIN;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
    CREATE ROLE authenticated NOLOGIN;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN
    CREATE ROLE service_role NOLOGIN BYPASSRLS;
  ELSE
    ALTER ROLE service_role BYPASSRLS;
  END IF;
END
$roles$;

CREATE SCHEMA auth;
CREATE TABLE auth.users (
  id uuid PRIMARY KEY
);

\ir ../../supabase/migrations/20261027160000_dcc_sandbox_persistence_foundation.sql

DO $assertions$
BEGIN
  IF NOT has_schema_privilege('anon', 'dcc_private', 'USAGE')
     AND NOT has_schema_privilege('authenticated', 'dcc_private', 'USAGE')
     AND has_schema_privilege('service_role', 'dcc_private', 'USAGE') THEN
    NULL;
  ELSE
    RAISE EXCEPTION 'schema usage grants are not fail-closed for browser roles';
  END IF;

  IF has_table_privilege('anon', 'dcc_private.operator_grants', 'SELECT')
     OR has_table_privilege('authenticated', 'dcc_private.operator_grants', 'SELECT')
     OR has_table_privilege('anon', 'dcc_private.audit_events', 'INSERT')
     OR has_table_privilege('authenticated', 'dcc_private.audit_events', 'INSERT') THEN
    RAISE EXCEPTION 'browser role unexpectedly has DCC table privileges';
  END IF;

  IF NOT has_table_privilege('service_role', 'dcc_private.operator_grants', 'SELECT')
     OR NOT has_table_privilege('service_role', 'dcc_private.operator_grants', 'INSERT') THEN
    RAISE EXCEPTION 'service_role expected table privileges are missing';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'dcc_private' AND c.relname = 'audit_events' AND c.relrowsecurity
  ) THEN
    RAISE EXCEPTION 'audit_events RLS is not enabled';
  END IF;
END
$assertions$;

INSERT INTO auth.users (id) VALUES
  ('00000000-0000-0000-0000-000000000001'),
  ('00000000-0000-0000-0000-000000000002');

INSERT INTO dcc_private.operator_grants (auth_user_id, status, provisioned_at)
VALUES ('00000000-0000-0000-0000-000000000001', 'active', now());

INSERT INTO dcc_private.operator_grants (auth_user_id, status)
VALUES ('00000000-0000-0000-0000-000000000002', 'pending');

INSERT INTO dcc_private.approvals (
  action_id, target_type, target_id, intent_sha256, requested_by,
  status, reason, expires_at
) VALUES (
  'test.action', 'school', 'school-test',
  repeat('a', 64), '00000000-0000-0000-0000-000000000001',
  'pending', 'isolated runtime contract test', now() + interval '1 hour'
);

INSERT INTO dcc_private.idempotency_records (
  operator_user_id, action_id, idempotency_key, intent_sha256, expires_at
) VALUES (
  '00000000-0000-0000-0000-000000000001', 'test.action',
  'runtime-test-key-000001', repeat('b', 64), now() + interval '1 hour'
);

INSERT INTO dcc_private.audit_events (action_id, outcome)
VALUES ('test.action', 'accepted');

DO $immutability$
BEGIN
  BEGIN
    UPDATE dcc_private.audit_events SET reason_code = 'tampered';
    RAISE EXCEPTION 'audit UPDATE unexpectedly succeeded';
  EXCEPTION WHEN insufficient_privilege THEN
    IF SQLERRM <> 'dcc_audit_events_are_append_only' THEN
      RAISE;
    END IF;
  END;

  BEGIN
    DELETE FROM dcc_private.audit_events;
    RAISE EXCEPTION 'audit DELETE unexpectedly succeeded';
  EXCEPTION WHEN insufficient_privilege THEN
    IF SQLERRM <> 'dcc_audit_events_are_append_only' THEN
      RAISE;
    END IF;
  END;
END
$immutability$;

DO $constraints$
BEGIN
  BEGIN
    INSERT INTO dcc_private.idempotency_records (
      operator_user_id, action_id, idempotency_key, intent_sha256, expires_at
    ) VALUES (
      '00000000-0000-0000-0000-000000000001', 'test.action',
      'runtime-test-key-000001', repeat('b', 64), now() + interval '1 hour'
    );
    RAISE EXCEPTION 'duplicate idempotency reservation unexpectedly succeeded';
  EXCEPTION WHEN unique_violation THEN
    NULL;
  END;

  BEGIN
    INSERT INTO dcc_private.approvals (
      action_id, target_type, target_id, intent_sha256, requested_by,
      approved_by, status, reason, expires_at, approved_at
    ) VALUES (
      'test.action', 'school', 'school-test', repeat('c', 64),
      '00000000-0000-0000-0000-000000000001',
      '00000000-0000-0000-0000-000000000001',
      'approved', 'self-approval must fail', now() + interval '1 hour', now()
    );
    RAISE EXCEPTION 'self-approval unexpectedly succeeded';
  EXCEPTION WHEN check_violation THEN
    NULL;
  END;
END
$constraints$;

SELECT 'DCC persistence migration runtime test passed' AS result;
