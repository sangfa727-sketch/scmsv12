\set ON_ERROR_STOP on

-- This file runs only against a disposable PostgreSQL service in CI.

CREATE SCHEMA IF NOT EXISTS private;
CREATE SCHEMA IF NOT EXISTS extensions;
CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA extensions;

DO $roles$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='anon') THEN CREATE ROLE anon NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='authenticated') THEN CREATE ROLE authenticated NOLOGIN; END IF;
END
$roles$;

CREATE TABLE public.teachers (
  teacher_id text PRIMARY KEY,
  school_id text NOT NULL,
  role text NOT NULL,
  status text NOT NULL DEFAULT 'active',
  must_change_password boolean NOT NULL DEFAULT false,
  password_hash text,
  password_changed_at timestamptz,
  teacher_name text,
  photo_url text
);
CREATE TABLE public.app_web_sessions (
  session_token text PRIMARY KEY,
  teacher_id text NOT NULL,
  school_id text NOT NULL,
  role text NOT NULL,
  expires_at timestamptz NOT NULL
);

INSERT INTO public.teachers(teacher_id,school_id,role,status,must_change_password,password_hash,teacher_name) VALUES
 ('pending-admin','school-a','admin','active',true,extensions.crypt('InitialPin123',extensions.gen_salt('bf',10)),'Pending Admin'),
 ('normal-admin','school-a','admin','active',false,extensions.crypt('CorrectOldPassword',extensions.gen_salt('bf',10)),'Normal Admin'),
 ('moved-teacher','school-b','teacher','active',false,extensions.crypt('CorrectOldPassword',extensions.gen_salt('bf',10)),'Moved Teacher'),
 ('role-changed','school-a','admin','active',false,extensions.crypt('CorrectOldPassword',extensions.gen_salt('bf',10)),'Role Changed');

INSERT INTO public.app_web_sessions(session_token,teacher_id,school_id,role,expires_at) VALUES
 ('pending-token','pending-admin','school-a','admin',now()+interval '1 day'),
 ('pending-token-other','pending-admin','school-a','admin',now()+interval '1 day'),
 ('normal-token','normal-admin','school-a','admin',now()+interval '1 day'),
 ('normal-token-other','normal-admin','school-a','admin',now()+interval '1 day'),
 ('stale-school-token','moved-teacher','school-a','teacher',now()+interval '1 day'),
 ('stale-role-token','role-changed','school-a','teacher',now()+interval '1 day');

CREATE OR REPLACE FUNCTION public._scms_hash_password(p_password text)
RETURNS text LANGUAGE plpgsql IMMUTABLE SET search_path=public,extensions,pg_temp
AS $hash$
BEGIN
  IF p_password IS NULL OR length(p_password)<6 THEN RAISE EXCEPTION 'Password must be at least 6 characters'; END IF;
  RETURN extensions.crypt(p_password,extensions.gen_salt('bf',10));
END;
$hash$;

CREATE OR REPLACE FUNCTION private.web_has_permission(
  p_session_token text,p_permission_key text,p_class_name text DEFAULT NULL,p_subject_id bigint DEFAULT NULL
) RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp
AS $permission$
BEGIN
  RETURN EXISTS (
    SELECT 1 FROM public.app_web_sessions s
    JOIN public.teachers t ON t.teacher_id=s.teacher_id AND t.school_id=s.school_id AND t.role=s.role
    WHERE s.session_token=p_session_token AND s.expires_at>now() AND t.status='active'
  );
END;
$permission$;

CREATE OR REPLACE FUNCTION public._billing_session(p_session_token text)
RETURNS TABLE(v_school_id text,v_teacher_id text)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp
AS $billing$
BEGIN
  RETURN QUERY SELECT s.school_id,s.teacher_id
    FROM public.app_web_sessions s
    JOIN public.teachers t ON t.teacher_id=s.teacher_id AND t.school_id=s.school_id AND t.role=s.role
    WHERE s.session_token=p_session_token AND s.expires_at>now() AND t.status='active';
END;
$billing$;

CREATE OR REPLACE FUNCTION public._billing_admin_session(p_session_token text)
RETURNS TABLE(v_school_id text,v_teacher_id text)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp
AS $billing_admin$
BEGIN
  RETURN QUERY SELECT s.school_id,s.teacher_id
    FROM public.app_web_sessions s
    JOIN public.teachers t ON t.teacher_id=s.teacher_id AND t.school_id=s.school_id AND t.role=s.role
    WHERE s.session_token=p_session_token AND s.expires_at>now() AND t.status='active'
      AND t.role IN ('admin','super_admin');
END;
$billing_admin$;

CREATE OR REPLACE FUNCTION public.rpc_change_password(p_session_token text,p_old_password text,p_new_password text)
RETURNS jsonb LANGUAGE sql AS $dummy$ SELECT jsonb_build_object('ok',false,'error','not_implemented'); $dummy$;

CREATE OR REPLACE FUNCTION public.rpc_web_logout(p_session_token text)
RETURNS jsonb LANGUAGE sql AS $logout$ SELECT jsonb_build_object('ok',true); $logout$;

-- Generate isolated JSONB RPC fixtures with the same session-validation shapes
-- as the 63 Manual production RPCs targeted by the migration.
DO $fixtures$
DECLARE
  v_signature text;
  v_name text;
  v_type_text text;
  v_types text[];
  v_args text;
  v_join text;
  v_alias text;
  v_body text;
  v_i integer;
  v_signatures text[] := ARRAY[
    'public.rpc_add_health_visit(text,text,date,text,text,text)',
    'public.rpc_add_subject(text,text,text,text)',
    'public.rpc_add_term(text,text,text,integer,date,date,boolean)',
    'public.rpc_add_vaccination(text,text,text,date,text)',
    'public.rpc_admin_create_invite(text,text,text)',
    'public.rpc_admin_create_teacher(text,text,text,text,text,text)',
    'public.rpc_admin_create_teacher_v2(text,text,text,text,text,text,text)',
    'public.rpc_admin_reset_teacher_password(text,text,text)',
    'public.rpc_admin_create_teacher_card(text,text,timestamp with time zone)',
    'public.rpc_admin_deactivate_teacher(text,text)',
    'public.rpc_admin_list_invites(text)',
    'public.rpc_admin_list_teachers(text)',
    'public.rpc_admin_reactivate_teacher(text,text)',
    'public.rpc_admin_revoke_teacher_card(text,text)',
    'public.rpc_admin_set_teacher_login_name(text,text,text)',
    'public.rpc_admin_update_teacher_profile(text,text,text,text,text,text)',
    'public.rpc_chat_admin_grade_targets(text)',
    'public.rpc_chat_announcement_list(text,integer)',
    'public.rpc_chat_announcement_mark_read(text,uuid)',
    'public.rpc_chat_department_admin_set_members(text,bigint,text[])',
    'public.rpc_chat_department_admin_upsert(text,text,text,boolean)',
    'public.rpc_chat_department_list(text)',
    'public.rpc_chat_department_mark_read(text,bigint)',
    'public.rpc_chat_department_open(text,bigint,integer)',
    'public.rpc_chat_department_send(text,bigint,text)',
    'public.rpc_chat_direct_conversations(text)',
    'public.rpc_chat_direct_mark_read(text,bigint)',
    'public.rpc_chat_direct_messages(text,bigint,integer)',
    'public.rpc_chat_direct_open(text,text)',
    'public.rpc_chat_direct_send(text,bigint,text,bigint)',
    'public.rpc_chat_grade_list(text)',
    'public.rpc_chat_grade_mark_read(text,text)',
    'public.rpc_chat_grade_open(text,text,integer)',
    'public.rpc_chat_grade_send(text,text,text)',
    'public.rpc_chat_grade_targets(text)',
    'public.rpc_chat_group_create(text,text,text,text,timestamp with time zone,timestamp with time zone,jsonb)',
    'public.rpc_chat_group_list(text,text,integer)',
    'public.rpc_chat_group_mark_read(text,bigint)',
    'public.rpc_chat_group_open(text,bigint)',
    'public.rpc_chat_group_send(text,bigint,text)',
    'public.rpc_chat_inquiry_create(text,text,text,text,text)',
    'public.rpc_chat_inquiry_list(text,text,integer)',
    'public.rpc_chat_inquiry_mark_read(text,bigint)',
    'public.rpc_chat_inquiry_open(text,bigint)',
    'public.rpc_chat_inquiry_send(text,bigint,text)',
    'public.rpc_chat_inquiry_update(text,bigint,text,text)',
    'public.rpc_chat_recipient_preview(text,text,text)',
    'public.rpc_chat_staff_directory(text)',
    'public.rpc_delete_health_visit(text,bigint)',
    'public.rpc_delete_vaccination(text,bigint)',
    'public.rpc_get_chat_messages(text,text,integer)',
    'public.rpc_get_health_profile(text,text)',
    'public.rpc_get_monthly_summary(text,text)',
    'public.rpc_register_student(text,text,text,text,text,text,date,text,text,text,text)',
    'public.rpc_send_chat_message(text,text,text)',
    'public.rpc_set_my_ui_prefs(text,jsonb)',
    'public.rpc_set_school_branding(text,jsonb)',
    'public.rpc_set_school_cover(text,text)',
    'public.rpc_set_school_logo(text,text)',
    'public.rpc_set_teacher_photo(text,text)',
    'public.rpc_update_school_config_web(text,jsonb)',
    'public.rpc_upsert_health_profile(text,text,text,text,text,text,text,text,text,text,text)',
    'public.rpc_web_bootstrap(text)'
  ];
BEGIN
  FOREACH v_signature IN ARRAY v_signatures LOOP
    v_name := split_part(split_part(v_signature,'.',2),'(',1);
    v_type_text := substring(v_signature from '\((.*)\)$');
    v_types := string_to_array(v_type_text,',');
    v_args := 'p_session_token text';
    IF array_length(v_types,1)>1 THEN
      FOR v_i IN 2..array_length(v_types,1) LOOP
        v_args := v_args || format(', p_arg_%s %s',v_i,trim(v_types[v_i]));
      END LOOP;
    END IF;

    v_alias := 't';
    IF v_name='rpc_admin_create_teacher_card' THEN v_alias := 'admin_teacher'; END IF;

    IF v_name IN ('rpc_get_monthly_summary','rpc_set_my_ui_prefs','rpc_set_school_cover','rpc_set_school_logo') THEN
      v_join := 'JOIN public.teachers t ON t.teacher_id = s.teacher_id';
    ELSIF v_name='rpc_set_teacher_photo' THEN
      v_join := 'JOIN public.teachers t ON t.teacher_id = s.teacher_id AND t.school_id = s.school_id';
    ELSIF v_name='rpc_admin_create_teacher_card' THEN
      v_join := 'JOIN public.teachers admin_teacher ON admin_teacher.teacher_id = s.teacher_id AND s.school_id = admin_teacher.school_id AND s.role = admin_teacher.role';
    ELSE
      v_join := 'JOIN public.teachers t ON t.teacher_id = s.teacher_id AND t.school_id = s.school_id AND t.role = s.role';
    END IF;

    IF v_name='rpc_set_my_ui_prefs' THEN
      v_body := $body$
DECLARE v_sess record;
BEGIN
  SELECT s.teacher_id INTO v_sess FROM public.app_web_sessions s
  JOIN public.teachers t ON t.teacher_id = s.teacher_id
  WHERE s.session_token=p_session_token AND s.expires_at>now() AND t.status='active' LIMIT 1;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok',false,'error','invalid_session'); END IF;
  UPDATE public.teachers SET teacher_name=teacher_name WHERE teacher_id=v_sess.teacher_id;
  RETURN jsonb_build_object('ok',true);
END;
$body$;
    ELSIF v_name IN ('rpc_admin_create_teacher','rpc_admin_create_teacher_v2','rpc_admin_reset_teacher_password') THEN
      v_body := format($body$
DECLARE v_sess record;
BEGIN
  SELECT s.teacher_id,s.school_id,s.role INTO v_sess
    FROM public.app_web_sessions s
    %s
   WHERE s.session_token=p_session_token AND s.expires_at>now()
     AND %s.status='active'
   LIMIT 1;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok',false,'error','invalid_session'); END IF;
  -- Model the existing target-teacher write; this is not a session gate.
  UPDATE public.teachers SET must_change_password=true WHERE teacher_id=v_sess.teacher_id;
  RETURN jsonb_build_object('ok',true);
END;
$body$,v_join,v_alias);
    ELSE
      v_body := format($body$
DECLARE v_sess record;
BEGIN
  SELECT s.teacher_id,s.school_id,s.role INTO v_sess
    FROM public.app_web_sessions s
    %s
   WHERE s.session_token=p_session_token AND s.expires_at>now()
     AND %s.status='active'
   LIMIT 1;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok',false,'error','invalid_session'); END IF;
  RETURN jsonb_build_object('ok',true,'school_id',v_sess.school_id);
END;
$body$,v_join,v_alias);
    END IF;

    EXECUTE format(
      'CREATE FUNCTION public.%I(%s) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS %L',
      v_name,v_args,v_body
    );
  END LOOP;
END;
$fixtures$;

\ir ../../supabase/migrations/20261116131916_enforce_first_login_password_gate.sql
\ir ../../supabase/migrations/20261204100000_revoke_other_web_sessions_on_password_change.sql

DO $assertions$
DECLARE
  v_count integer;
  v_result jsonb;
  v_before_hash text;
  v_definition text;
BEGIN
  SELECT count(*) INTO v_count
  FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
  WHERE n.nspname='public'
    AND pg_get_function_identity_arguments(p.oid) LIKE 'p_session_token text%'
    AND pg_get_functiondef(p.oid) ILIKE '%app_web_sessions%'
    AND regexp_match(pg_get_functiondef(p.oid),
       'COALESCE[(][a-z_][a-z_0-9]*[.]must_change_password,[[:space:]]*false[)][[:space:]]*=[[:space:]]*false','i') IS NOT NULL
    AND p.proname NOT IN ('rpc_web_logout','_billing_session','_billing_admin_session','rpc_change_password');
  IF v_count<>63 THEN RAISE EXCEPTION 'Expected 63 Manual direct RPC gates, found %',v_count; END IF;

  IF private.web_has_permission('pending-token','students.view') IS DISTINCT FROM false THEN
    RAISE EXCEPTION 'Shared permission helper allowed a pending-password session';
  END IF;
  IF private.web_has_permission('normal-token','students.view') IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Shared permission helper rejected a normal session';
  END IF;
  IF EXISTS(SELECT 1 FROM public._billing_session('pending-token')) THEN
    RAISE EXCEPTION 'Billing session helper allowed a pending-password session';
  END IF;
  IF EXISTS(SELECT 1 FROM public._billing_admin_session('pending-token')) THEN
    RAISE EXCEPTION 'Billing admin helper allowed a pending-password session';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM public._billing_admin_session('normal-token')) THEN
    RAISE EXCEPTION 'Billing admin helper rejected a normal admin';
  END IF;

  v_result := public.rpc_web_bootstrap('pending-token');
  IF v_result->>'error' IS DISTINCT FROM 'invalid_session' THEN
    RAISE EXCEPTION 'Bootstrap exposed data before password change: %',v_result;
  END IF;
  v_result := public.rpc_add_health_visit('pending-token',NULL,NULL,NULL,NULL,NULL);
  IF v_result->>'error' IS DISTINCT FROM 'invalid_session' THEN
    RAISE EXCEPTION 'Direct Manual RPC allowed pending-password session: %',v_result;
  END IF;
  v_result := public.rpc_admin_create_teacher_card('pending-token','not-used',NULL);
  IF v_result->>'error' IS DISTINCT FROM 'invalid_session' THEN
    RAISE EXCEPTION 'Admin direct RPC allowed pending-password session: %',v_result;
  END IF;

  -- Tenant and role identity binding must reject stale sessions on all five repaired RPCs.
  IF public.rpc_get_monthly_summary('stale-school-token',NULL)->>'error' IS DISTINCT FROM 'invalid_session' THEN
    RAISE EXCEPTION 'Monthly summary accepted a stale school session';
  END IF;
  IF public.rpc_set_my_ui_prefs('stale-school-token','{}'::jsonb)->>'error' IS DISTINCT FROM 'invalid_session' THEN
    RAISE EXCEPTION 'UI preferences accepted a stale school session';
  END IF;
  IF public.rpc_set_school_cover('stale-school-token','x')->>'error' IS DISTINCT FROM 'invalid_session' THEN
    RAISE EXCEPTION 'School cover accepted a stale school session';
  END IF;
  IF public.rpc_set_school_logo('stale-school-token','x')->>'error' IS DISTINCT FROM 'invalid_session' THEN
    RAISE EXCEPTION 'School logo accepted a stale school session';
  END IF;
  IF public.rpc_set_teacher_photo('stale-role-token','x')->>'error' IS DISTINCT FROM 'invalid_session' THEN
    RAISE EXCEPTION 'Teacher photo accepted a stale role session';
  END IF;

  -- Logout remains available during the forced-password state.
  v_result := public.rpc_web_logout('pending-token');
  IF v_result->>'ok' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'Logout was blocked for pending-password session';
  END IF;

  -- First-time change must work without the old password and unlock protected RPCs.
  v_result := public.rpc_change_password('pending-token',NULL,'FreshPassword123');
  IF v_result->>'ok' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'First-time password change failed: %',v_result;
  END IF;
  IF (SELECT must_change_password FROM public.teachers WHERE teacher_id='pending-admin') IS DISTINCT FROM false THEN
    RAISE EXCEPTION 'First-time password change did not clear must_change_password';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.app_web_sessions WHERE session_token='pending-token')
     OR EXISTS (SELECT 1 FROM public.app_web_sessions WHERE session_token='pending-token-other') THEN
    RAISE EXCEPTION 'First-time password change must preserve only the current session';
  END IF;
  IF private.web_has_permission('pending-token','students.view') IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Password-complete session remains blocked';
  END IF;
  IF public.rpc_web_bootstrap('pending-token')->>'ok' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'Bootstrap did not recover after password change';
  END IF;

  -- NULL old-password must not bypass normal password change.
  SELECT password_hash INTO v_before_hash FROM public.teachers WHERE teacher_id='normal-admin';
  v_result := public.rpc_change_password('normal-token',NULL,'AnotherPassword123');
  IF v_result->>'error' IS DISTINCT FROM 'wrong_old_password' THEN
    RAISE EXCEPTION 'NULL old password bypassed normal password change: %',v_result;
  END IF;
  IF (SELECT password_hash FROM public.teachers WHERE teacher_id='normal-admin') IS DISTINCT FROM v_before_hash THEN
    RAISE EXCEPTION 'Rejected NULL old-password attempt changed the stored hash';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.app_web_sessions WHERE session_token='normal-token-other') THEN
    RAISE EXCEPTION 'Rejected password change revoked another session';
  END IF;
  v_result := public.rpc_change_password('normal-token','CorrectOldPassword','AnotherPassword123');
  IF v_result->>'ok' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'Correct old password was rejected: %',v_result;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.app_web_sessions WHERE session_token='normal-token')
     OR EXISTS (SELECT 1 FROM public.app_web_sessions WHERE session_token='normal-token-other') THEN
    RAISE EXCEPTION 'Normal password change must preserve only the current session';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.app_web_sessions WHERE session_token='stale-school-token') THEN
    RAISE EXCEPTION 'Password change revoked another teacher session';
  END IF;

  v_definition := pg_get_functiondef('public.rpc_change_password(text,text,text)'::regprocedure);
  IF v_definition NOT ILIKE '%FOR UPDATE OF s, t%' THEN
    RAISE EXCEPTION 'Password change does not serialize concurrent attempts';
  END IF;
  IF v_definition NOT ILIKE '%IS NOT TRUE%' THEN
    RAISE EXCEPTION 'NULL-safe old-password comparison is missing';
  END IF;
  IF v_definition NOT ILIKE '%DELETE FROM public.app_web_sessions%'
     OR v_definition NOT ILIKE '%session_token <> p_session_token%' THEN
    RAISE EXCEPTION 'Password change does not revoke other sessions while preserving the current session';
  END IF;
END;
$assertions$;

SELECT 'PASS: forced-password gate covers 63 Manual staff RPCs, shared helpers, bootstrap, tenant/role binding, logout, first-time change, NULL-old-password rejection, and row locking' AS result;

