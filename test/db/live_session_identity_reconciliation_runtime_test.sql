\set ON_ERROR_STOP on

-- Disposable PostgreSQL runtime test for forward-only Live identity reconciliation.
DO $roles$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN CREATE ROLE anon NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN CREATE ROLE authenticated NOLOGIN; END IF;
END
$roles$;

DROP TABLE IF EXISTS public.app_web_sessions CASCADE;
DROP TABLE IF EXISTS public.teachers CASCADE;
CREATE TABLE public.teachers (
  teacher_id text PRIMARY KEY,
  school_id text NOT NULL,
  role text NOT NULL,
  status text NOT NULL
);
CREATE TABLE public.app_web_sessions (
  session_token text PRIMARY KEY,
  teacher_id text NOT NULL,
  school_id text NOT NULL,
  role text NOT NULL,
  expires_at timestamptz NOT NULL,
  last_seen_at timestamptz
);

INSERT INTO public.teachers (teacher_id, school_id, role, status) VALUES
 ('teacher_ok','school_a','teacher','active'),
 ('teacher_admin','school_a','admin','active'),
 ('teacher_moved','school_b','teacher','active'),
 ('teacher_promoted','school_a','admin','active'),
 ('teacher_inactive','school_a','teacher','inactive'),
 ('teacher_deleted','school_a','teacher','active');

INSERT INTO public.app_web_sessions (session_token,teacher_id,school_id,role,expires_at) VALUES
 ('ok','teacher_ok','school_a','teacher',now()+interval '1 hour'),
 ('admin','teacher_admin','school_a','admin',now()+interval '1 hour'),
 ('stale_school','teacher_moved','school_a','teacher',now()+interval '1 hour'),
 ('stale_role','teacher_promoted','school_a','teacher',now()+interval '1 hour'),
 ('inactive','teacher_inactive','school_a','teacher',now()+interval '1 hour'),
 ('deleted','teacher_deleted','school_a','teacher',now()+interval '1 hour'),
 ('already_expired','teacher_ok','school_a','teacher',now()-interval '1 hour');

\i supabase/migrations/20261024120000_reconcile_live_session_identity_hardening.sql

DO $assert$
DECLARE
  v_school text;
  v_teacher text;
  v_trigger_count integer;
  v_helper_count integer;
BEGIN
  IF (SELECT expires_at > now() FROM public.app_web_sessions WHERE session_token='ok') IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'valid session unexpectedly expired by reconciliation';
  END IF;
  IF EXISTS (SELECT 1 FROM public.app_web_sessions WHERE session_token IN ('stale_school','stale_role','inactive','deleted') AND expires_at > now()) THEN
    RAISE EXCEPTION 'backfill failed to expire stale identity session';
  END IF;

  SELECT v_school_id, v_teacher_id INTO v_school, v_teacher FROM public._billing_session('ok');
  IF v_school IS DISTINCT FROM 'school_a' OR v_teacher IS DISTINCT FROM 'teacher_ok' THEN
    RAISE EXCEPTION 'valid session rejected by billing helper';
  END IF;
  IF EXISTS (SELECT 1 FROM public._billing_session('stale_school')) OR
     EXISTS (SELECT 1 FROM public._billing_session('stale_role')) OR
     EXISTS (SELECT 1 FROM public._billing_session('inactive')) OR
     EXISTS (SELECT 1 FROM public._billing_session('deleted')) OR
     EXISTS (SELECT 1 FROM public._billing_session('already_expired')) THEN
    RAISE EXCEPTION 'billing helper accepted a stale, inactive, deleted, or expired session';
  END IF;
  SELECT v_school_id, v_teacher_id INTO v_school, v_teacher FROM public._billing_admin_session('admin');
  IF v_school IS DISTINCT FROM 'school_a' OR v_teacher IS DISTINCT FROM 'teacher_admin' THEN
    RAISE EXCEPTION 'valid admin session rejected';
  END IF;
  IF EXISTS (SELECT 1 FROM public._billing_admin_session('ok')) THEN
    RAISE EXCEPTION 'non-admin session accepted by admin helper';
  END IF;

  UPDATE public.teachers SET school_id='school_b' WHERE teacher_id='teacher_ok';
  IF (SELECT expires_at > now() FROM public.app_web_sessions WHERE session_token='ok') IS DISTINCT FROM false THEN
    RAISE EXCEPTION 'teacher school change did not revoke active session';
  END IF;

  UPDATE public.teachers SET status='inactive' WHERE teacher_id='teacher_admin';
  IF (SELECT expires_at > now() FROM public.app_web_sessions WHERE session_token='admin') IS DISTINCT FROM false THEN
    RAISE EXCEPTION 'teacher status change did not revoke active session';
  END IF;

  INSERT INTO public.teachers (teacher_id,school_id,role,status) VALUES ('teacher_delete_later','school_a','teacher','active');
  INSERT INTO public.app_web_sessions (session_token,teacher_id,school_id,role,expires_at)
  VALUES ('delete_later','teacher_delete_later','school_a','teacher',now()+interval '1 hour');
  DELETE FROM public.teachers WHERE teacher_id='teacher_delete_later';
  IF (SELECT expires_at > now() FROM public.app_web_sessions WHERE session_token='delete_later') IS DISTINCT FROM false THEN
    RAISE EXCEPTION 'teacher deletion did not revoke active session';
  END IF;

  SELECT count(*) INTO v_trigger_count FROM pg_trigger
   WHERE tgrelid='public.teachers'::regclass AND NOT tgisinternal
     AND tgname IN ('teachers_revoke_web_sessions_on_identity_change','teachers_revoke_web_sessions_on_delete');
  IF v_trigger_count <> 2 THEN RAISE EXCEPTION 'expected both identity-change and delete triggers'; END IF;

  SELECT count(*) INTO v_helper_count FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
   WHERE n.nspname='public' AND p.proname IN ('_billing_session','_billing_admin_session')
     AND p.prosecdef AND p.proconfig @> ARRAY['search_path=pg_catalog, pg_temp'];
  IF v_helper_count <> 2 THEN RAISE EXCEPTION 'billing helpers missing SECURITY DEFINER restricted search_path'; END IF;

  IF has_function_privilege('anon','public._billing_session(text)','EXECUTE')
     OR has_function_privilege('authenticated','public._billing_session(text)','EXECUTE')
     OR has_function_privilege('anon','public._billing_admin_session(text)','EXECUTE')
     OR has_function_privilege('authenticated','public._billing_admin_session(text)','EXECUTE') THEN
    RAISE EXCEPTION 'browser role retains direct execute on internal billing helper';
  END IF;
END
$assert$;

\echo 'PASS: stale-session backfill, valid session preservation, billing school/role binding, restricted search_path, grants, update/delete revocation triggers'
