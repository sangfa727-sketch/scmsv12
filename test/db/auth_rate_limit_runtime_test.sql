\set ON_ERROR_STOP on

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN CREATE ROLE anon; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN CREATE ROLE authenticated; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN CREATE ROLE service_role; END IF;
END $$;

\i supabase/migrations/20261204130000_auth_rate_limit_foundation.sql

BEGIN;
DO $$
DECLARE
  v jsonb;
  v_hash text := repeat('c', 64);
BEGIN
  v := public.rpc_auth_rate_limit(v_hash, 900, 2);
  IF v->>'allowed' IS DISTINCT FROM 'true' OR (v->>'attempts')::integer <> 1 THEN
    RAISE EXCEPTION 'first attempt should be allowed: %', v;
  END IF;

  v := public.rpc_auth_rate_limit(v_hash, 900, 2);
  IF v->>'allowed' IS DISTINCT FROM 'true' OR (v->>'attempts')::integer <> 2 THEN
    RAISE EXCEPTION 'second attempt should be allowed: %', v;
  END IF;

  v := public.rpc_auth_rate_limit(v_hash, 900, 2);
  IF v->>'allowed' IS DISTINCT FROM 'false' OR (v->>'attempts')::integer <> 3
     OR (v->>'retry_after_seconds')::integer <= 0 THEN
    RAISE EXCEPTION 'third attempt should be blocked with retry time: %', v;
  END IF;

  UPDATE private.auth_rate_limits
     SET window_started_at = now() - interval '16 minutes',
         updated_at = now()
   WHERE key_hash = v_hash;

  v := public.rpc_auth_rate_limit(v_hash, 900, 2);
  IF v->>'allowed' IS DISTINCT FROM 'true' OR (v->>'attempts')::integer <> 1 THEN
    RAISE EXCEPTION 'expired window should reset: %', v;
  END IF;

  IF has_table_privilege('anon', 'private.auth_rate_limits', 'SELECT')
     OR has_table_privilege('authenticated', 'private.auth_rate_limits', 'INSERT') THEN
    RAISE EXCEPTION 'browser roles must not access the rate-limit table directly';
  END IF;

  IF has_function_privilege('anon', 'public.rpc_auth_rate_limit(text,integer,integer)', 'EXECUTE')
     OR has_function_privilege('authenticated', 'public.rpc_auth_rate_limit(text,integer,integer)', 'EXECUTE')
     OR NOT has_function_privilege('service_role', 'public.rpc_auth_rate_limit(text,integer,integer)', 'EXECUTE') THEN
    RAISE EXCEPTION 'rate-limit RPC grants are incorrect';
  END IF;

  BEGIN
    PERFORM public.rpc_auth_rate_limit('invalid-hash', 900, 5);
    RAISE EXCEPTION 'invalid hash should be rejected';
  EXCEPTION WHEN invalid_parameter_value THEN
    NULL;
  END;

  BEGIN
    PERFORM public.rpc_auth_rate_limit(repeat('d', 64), 1, 5);
    RAISE EXCEPTION 'too-short window should be rejected';
  EXCEPTION WHEN invalid_parameter_value THEN
    NULL;
  END;

  INSERT INTO private.auth_rate_limits (key_hash, window_started_at, attempts, updated_at)
  SELECT lpad(to_hex(g), 64, '0'), now() - interval '25 hours', 1, now() - interval '25 hours'
    FROM generate_series(1, 1005) AS g
  ON CONFLICT (key_hash) DO NOTHING;

  PERFORM public.rpc_auth_rate_limit(repeat('e', 64), 900, 10);

  IF (SELECT count(*) FROM private.auth_rate_limits
       WHERE updated_at < now() - interval '24 hours') <> 5 THEN
    RAISE EXCEPTION 'cleanup must remove no more than 1000 stale rows per call';
  END IF;
END $$;
ROLLBACK;
