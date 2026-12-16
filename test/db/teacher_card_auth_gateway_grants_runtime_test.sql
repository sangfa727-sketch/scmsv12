\set ON_ERROR_STOP on

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN CREATE ROLE anon; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN CREATE ROLE authenticated; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN CREATE ROLE service_role; END IF;
END $$;

-- Minimal function stubs let this harness verify ACL behavior in an isolated DB.
CREATE OR REPLACE FUNCTION public.rpc_teacher_login(text, text, text)
RETURNS jsonb LANGUAGE sql AS $$ SELECT '{}'::jsonb $$;
CREATE OR REPLACE FUNCTION public.rpc_teacher_login_by_login_name(text, text, text)
RETURNS jsonb LANGUAGE sql AS $$ SELECT '{}'::jsonb $$;
CREATE OR REPLACE FUNCTION public.rpc_email_login(text, text, text)
RETURNS jsonb LANGUAGE sql AS $$ SELECT '{}'::jsonb $$;
CREATE OR REPLACE FUNCTION public.rpc_email_signup(text, text, text, text, text, text)
RETURNS jsonb LANGUAGE sql AS $$ SELECT '{}'::jsonb $$;
CREATE OR REPLACE FUNCTION public.rpc_teacher_card_login_start(text)
RETURNS jsonb LANGUAGE sql AS $$ SELECT '{}'::jsonb $$;
CREATE OR REPLACE FUNCTION public.rpc_teacher_web_login(text, text, text)
RETURNS jsonb LANGUAGE sql AS $$ SELECT '{}'::jsonb $$;

-- Reproduce the explicit browser grants that existed before the gateway-only fix.
GRANT EXECUTE ON FUNCTION public.rpc_teacher_login(text, text, text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_teacher_login_by_login_name(text, text, text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_email_login(text, text, text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_email_signup(text, text, text, text, text, text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_teacher_card_login_start(text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_teacher_web_login(text, text, text) TO anon, authenticated;

\i supabase/migrations/20261208110000_teacher_card_auth_gateway_only.sql
\i supabase/migrations/20261217160000_auth_gateway_only_rpc_grants.sql

DO $$
DECLARE
  v_signature text;
  v_signatures text[] := ARRAY[
    'public.rpc_teacher_login(text,text,text)',
    'public.rpc_teacher_login_by_login_name(text,text,text)',
    'public.rpc_email_login(text,text,text)',
    'public.rpc_email_signup(text,text,text,text,text,text)',
    'public.rpc_teacher_card_login_start(text)',
    'public.rpc_teacher_web_login(text,text,text)'
  ];
BEGIN
  FOREACH v_signature IN ARRAY v_signatures LOOP
    IF has_function_privilege('anon', v_signature, 'EXECUTE')
       OR has_function_privilege('authenticated', v_signature, 'EXECUTE') THEN
      RAISE EXCEPTION 'browser role can bypass teacher-auth gateway: %', v_signature;
    END IF;

    IF NOT has_function_privilege('service_role', v_signature, 'EXECUTE') THEN
      RAISE EXCEPTION 'service_role lost required gateway execution: %', v_signature;
    END IF;
  END LOOP;
END $$;
