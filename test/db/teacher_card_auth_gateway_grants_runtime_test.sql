\set ON_ERROR_STOP on

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN CREATE ROLE anon; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN CREATE ROLE authenticated; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN CREATE ROLE service_role; END IF;
END $$;

CREATE OR REPLACE FUNCTION public.rpc_teacher_card_login_start(text)
RETURNS jsonb LANGUAGE sql AS $$ SELECT '{}'::jsonb $$;
CREATE OR REPLACE FUNCTION public.rpc_teacher_web_login(text, text, text)
RETURNS jsonb LANGUAGE sql AS $$ SELECT '{}'::jsonb $$;

\i supabase/migrations/20261208110000_teacher_card_auth_gateway_only.sql

DO $$
BEGIN
  IF has_function_privilege('anon', 'public.rpc_teacher_card_login_start(text)', 'EXECUTE')
     OR has_function_privilege('authenticated', 'public.rpc_teacher_card_login_start(text)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.rpc_teacher_web_login(text,text,text)', 'EXECUTE')
     OR has_function_privilege('authenticated', 'public.rpc_teacher_web_login(text,text,text)', 'EXECUTE') THEN
    RAISE EXCEPTION 'browser roles must not execute teacher card authentication RPCs directly';
  END IF;

  IF NOT has_function_privilege('service_role', 'public.rpc_teacher_card_login_start(text)', 'EXECUTE')
     OR NOT has_function_privilege('service_role', 'public.rpc_teacher_web_login(text,text,text)', 'EXECUTE') THEN
    RAISE EXCEPTION 'service_role must retain teacher card authentication RPC execution';
  END IF;
END $$;
