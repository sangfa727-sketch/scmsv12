\set ON_ERROR_STOP on
BEGIN;

CREATE SCHEMA IF NOT EXISTS private;
CREATE SCHEMA IF NOT EXISTS extensions;
CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA extensions;

DO $roles$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='anon') THEN
    CREATE ROLE anon NOLOGIN;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='authenticated') THEN
    CREATE ROLE authenticated NOLOGIN;
  END IF;
END
$roles$;

CREATE TABLE public.schools (
  school_id text PRIMARY KEY,
  school_name text NOT NULL,
  status text NOT NULL
);

CREATE TABLE public.teachers (
  teacher_id text PRIMARY KEY,
  school_id text NOT NULL,
  role text NOT NULL,
  status text NOT NULL,
  must_change_password boolean NOT NULL DEFAULT false
);

CREATE TABLE public.app_web_sessions (
  session_token text PRIMARY KEY,
  teacher_id text NOT NULL,
  school_id text NOT NULL,
  role text NOT NULL,
  expires_at timestamptz NOT NULL
);

CREATE TABLE public.permission_definitions (
  permission_key text PRIMARY KEY,
  category text NOT NULL,
  description text NOT NULL,
  scope_type text NOT NULL,
  is_sensitive boolean NOT NULL DEFAULT false,
  is_active boolean NOT NULL DEFAULT true
);

CREATE TABLE public.role_permissions (
  role text NOT NULL,
  permission_key text NOT NULL,
  allowed boolean NOT NULL,
  PRIMARY KEY(role, permission_key)
);

CREATE TABLE private.ai_action_execution_registry (
  action text PRIMARY KEY,
  rpc text NOT NULL,
  risk text NOT NULL,
  confirmation_required boolean NOT NULL,
  permission_key text,
  scope_type text,
  classification text,
  active boolean NOT NULL DEFAULT true
);

-- Minimal function fixtures let the migration patch the exact active-teacher
-- predicate used by both authorization phases and canonical registry lookup.
CREATE OR REPLACE FUNCTION public.rpc_ai_execution_authorize(
  p_session_token text,
  p_action text,
  p_rpc text,
  p_permission_key text,
  p_class_name text DEFAULT NULL,
  p_subject_id bigint DEFAULT NULL,
  p_confirmed boolean DEFAULT false
) RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE v_sess record;
BEGIN
  SELECT s.teacher_id,s.school_id,s.role INTO v_sess
    FROM public.app_web_sessions s
    JOIN public.teachers t
      ON t.teacher_id=s.teacher_id AND t.school_id=s.school_id AND t.role=s.role
   WHERE s.session_token=p_session_token
     AND s.expires_at>now()
     AND t.status='active'
   LIMIT 1;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok',false,'error','invalid_session'); END IF;
  RETURN jsonb_build_object('ok',true,'authorized',true);
END;
$function$;

CREATE OR REPLACE FUNCTION public.rpc_ai_execution_authorize(
  p_session_token text,
  p_action text,
  p_rpc text,
  p_permission_key text,
  p_class_name text,
  p_subject_id bigint,
  p_confirmed boolean,
  p_confirmation_id text,
  p_action_digest text,
  p_execution_idempotency_key text
) RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE v_sess record;
BEGIN
  SELECT s.teacher_id,s.school_id,s.role INTO v_sess
    FROM public.app_web_sessions s
    JOIN public.teachers t
      ON t.teacher_id=s.teacher_id AND t.school_id=s.school_id AND t.role=s.role
   WHERE s.session_token=p_session_token
     AND s.expires_at>now()
     AND t.status='active'
   LIMIT 1;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok',false,'error','invalid_session'); END IF;
  RETURN jsonb_build_object('ok',true,'authorized',true);
END;
$function$;

CREATE OR REPLACE FUNCTION private.rpc_ai_registry_lookup(
  p_session_token text,
  p_action text
) RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE v_session record;
BEGIN
  SELECT s.teacher_id,s.school_id,s.role INTO v_session
    FROM public.app_web_sessions s
   WHERE s.session_token=p_session_token AND s.expires_at>now()
   LIMIT 1;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok',false,'error','auth_required'); END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.teachers t
     WHERE t.teacher_id=v_session.teacher_id
       AND t.school_id=v_session.school_id
       AND t.role=v_session.role
       AND t.status='active'
  ) THEN
    RETURN jsonb_build_object('ok',false,'error','teacher_session_invalid');
  END IF;

  RETURN jsonb_build_object('ok',true,'active',true,'action',p_action);
END;
$function$;

CREATE TABLE public.subjects (
  id bigserial PRIMARY KEY,
  school_id text NOT NULL,
  subject_name text NOT NULL,
  subject_code text,
  display_order integer NOT NULL DEFAULT 0,
  is_active boolean NOT NULL DEFAULT true,
  subject_color text
);

CREATE TABLE public.terms (
  id bigserial PRIMARY KEY,
  school_id text NOT NULL,
  academic_year text NOT NULL,
  term_name text NOT NULL,
  term_order integer NOT NULL,
  start_date date,
  end_date date,
  is_current boolean NOT NULL DEFAULT false,
  notes text
);

CREATE TABLE public.audit_log (
  id bigserial PRIMARY KEY,
  ts timestamptz NOT NULL DEFAULT now(),
  actor text,
  action text NOT NULL,
  payload jsonb NOT NULL DEFAULT '{}'::jsonb,
  school_id text NOT NULL,
  source text NOT NULL
);

CREATE OR REPLACE FUNCTION private.web_has_permission(
  p_session_token text,
  p_permission_key text,
  p_class_name text DEFAULT NULL,
  p_subject_id bigint DEFAULT NULL
) RETURNS boolean
LANGUAGE sql
STABLE
AS $function$
  SELECT EXISTS (
    SELECT 1
      FROM public.app_web_sessions s
      JOIN public.teachers t
        ON t.teacher_id=s.teacher_id
       AND t.school_id=s.school_id
       AND t.role=s.role
      JOIN public.permission_definitions pd
        ON pd.permission_key=p_permission_key
       AND pd.is_active=true
      JOIN public.role_permissions rp
        ON rp.role=s.role
       AND rp.permission_key=pd.permission_key
       AND rp.allowed=true
     WHERE s.session_token=p_session_token
       AND s.expires_at>now()
       AND t.status='active'
  );
$function$;

INSERT INTO public.permission_definitions
  (permission_key,category,description,scope_type,is_sensitive,is_active)
VALUES
  ('dashboard.view','dashboard','Dashboard read access','global',false,true),
  ('health.view','health','View student health records','class',true,true),
  ('health.edit','health','Edit student health records','class',true,true);

INSERT INTO public.role_permissions(role,permission_key,allowed)
VALUES ('teacher','dashboard.view',true),
       ('admin','dashboard.view',true),
       ('super_admin','dashboard.view',true),
       ('teacher','health.view',true),
       ('admin','health.view',true),
       ('super_admin','health.view',true),
       ('teacher','health.edit',true),
       ('admin','health.edit',true),
       ('super_admin','health.edit',true);

INSERT INTO private.ai_action_execution_registry
  (action,rpc,risk,confirmation_required,permission_key,scope_type,classification,active)
VALUES
  ('get_subjects','rpc_get_subjects','read',false,NULL,NULL,NULL,true),
  ('get_terms','rpc_get_terms','read',false,NULL,NULL,NULL,true),
  ('get_attendance_audit','rpc_get_attendance_audit','read',false,NULL,NULL,NULL,true),
  ('add_health_visit','rpc_add_health_visit','high',true,'students.edit','global','health_mutation',true),
  ('add_vaccination','rpc_add_vaccination','high',true,'students.edit','global','health_mutation',true),
  ('delete_health_visit','rpc_delete_health_visit','high',true,'students.edit','global',NULL,true),
  ('delete_vaccination','rpc_delete_vaccination','high',true,'students.edit','global',NULL,true),
  ('get_health_profile','rpc_get_health_profile','high',true,'students.view','global','sensitive_read',true),
  ('upsert_health_profile','rpc_upsert_health_profile','high',true,'students.edit','global','health_mutation',true),
  ('get_my_data','rpc_get_my_data','read',false,NULL,NULL,NULL,true),
  ('get_monthly_summary','rpc_get_monthly_summary','read',false,NULL,NULL,NULL,true),
  ('parent_get_dashboard','rpc_parent_get_dashboard','read',false,NULL,NULL,NULL,true),
  ('parent_submit_leave_request','rpc_parent_submit_leave_request','read',false,NULL,NULL,NULL,true),
  ('telegram_connect_start','rpc_telegram_connect_start','read',false,NULL,NULL,NULL,true),
  ('telegram_connect_finish','rpc_telegram_connect_finish','read',false,NULL,NULL,NULL,true),
  ('telegram_disconnect','rpc_telegram_disconnect','read',false,NULL,NULL,NULL,true),
  ('web_bootstrap','rpc_web_bootstrap','read',false,NULL,NULL,NULL,true),
  ('web_logout','rpc_web_logout','read',false,NULL,NULL,NULL,true);

INSERT INTO public.schools(school_id,school_name,status)
VALUES ('school-a','Synthetic School A','active'),
       ('school-b','Synthetic School B','active');

INSERT INTO public.teachers(teacher_id,school_id,role,status,must_change_password)
VALUES ('teacher-a','school-a','teacher','active',false),
       ('admin-a','school-a','admin','active',false),
       ('teacher-password-change','school-a','admin','active',true),
       ('admin-b','school-b','admin','active',false);

INSERT INTO public.app_web_sessions(session_token,teacher_id,school_id,role,expires_at)
VALUES ('token-teacher-a','teacher-a','school-a','teacher',now()+interval '1 day'),
       ('token-admin-a','admin-a','school-a','admin',now()+interval '1 day'),
       ('token-pw-required','teacher-password-change','school-a','admin',now()+interval '1 day'),
       ('token-admin-b','admin-b','school-b','admin',now()+interval '1 day');

INSERT INTO public.subjects(school_id,subject_name,subject_code,display_order,is_active,subject_color)
VALUES ('school-a','Mathematics','MATH',1,true,'blue'),
       ('school-b','Science','SCI',1,true,'green');

INSERT INTO public.terms(school_id,academic_year,term_name,term_order,start_date,end_date,is_current,notes)
VALUES ('school-a','2026-2027','Term 1',1,'2026-06-01','2026-10-31',true,'A-only note'),
       ('school-b','2026-2027','Term B',1,'2026-06-01','2026-10-31',true,'B-only note');

INSERT INTO public.audit_log(school_id,source,action,actor,payload)
VALUES ('school-a','web','attendance.save','admin-a',
        '{"class":"G1","date":"2026-10-30","records_count":3}'::jsonb),
       ('school-b','web','attendance.save','admin-b',
        '{"class":"G2","date":"2026-10-30","records_count":5}'::jsonb);

\ir ../../supabase/migrations/20261101130000_ai_action_registry_fail_closed.sql

DO $mapping$
DECLARE
  v_count integer;
  v_result jsonb;
BEGIN
  SELECT count(*) INTO v_count
    FROM private.ai_action_execution_registry
   WHERE active=true
     AND action IN ('get_subjects','get_terms')
     AND permission_key='academics.catalog.view'
     AND scope_type='global'
     AND risk='read'
     AND confirmation_required=false;
  IF v_count<>2 THEN
    RAISE EXCEPTION 'Academic catalog actions were not mapped exactly: %',v_count;
  END IF;

  SELECT count(*) INTO v_count
    FROM private.ai_action_execution_registry
   WHERE active=true
     AND action IN (
       'add_health_visit','add_vaccination','delete_health_visit',
       'delete_vaccination','get_health_profile','upsert_health_profile'
     )
     AND scope_type='class'
     AND risk='high'
     AND confirmation_required=true
     AND permission_key=CASE WHEN action='get_health_profile' THEN 'health.view' ELSE 'health.edit' END
     AND classification=CASE WHEN action='get_health_profile' THEN 'sensitive_read' ELSE 'health_mutation' END;
  IF v_count<>6 THEN
    RAISE EXCEPTION 'All Health actions must use dedicated class-scoped Health permissions: %',v_count;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM private.ai_action_execution_registry
     WHERE action='get_attendance_audit'
       AND active=true
       AND permission_key='attendance.audit.view'
       AND scope_type='global'
       AND risk='high'
       AND confirmation_required=true
  ) THEN
    RAISE EXCEPTION 'Attendance audit must be a confirmed sensitive read';
  END IF;

  SELECT count(*) INTO v_count
    FROM private.ai_action_execution_registry
   WHERE action IN (
     'get_my_data','get_monthly_summary','parent_get_dashboard',
     'parent_submit_leave_request','telegram_connect_start',
     'telegram_connect_finish','telegram_disconnect','web_bootstrap','web_logout'
   ) AND active=false;
  IF v_count<>9 THEN
    RAISE EXCEPTION 'Expected 9 unsupported actions to fail closed; got %',v_count;
  END IF;

  v_result := public.rpc_ai_execution_authorize(
    'token-pw-required','get_students','rpc_get_students','students.view',NULL,NULL,false
  );
  IF v_result->>'error' IS DISTINCT FROM 'invalid_session' THEN
    RAISE EXCEPTION 'AI preflight must reject a session requiring password change: %',v_result;
  END IF;

  v_result := public.rpc_ai_execution_authorize(
    'token-teacher-a','get_students','rpc_get_students','students.view',NULL,NULL,false
  );
  IF v_result->>'ok' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'AI preflight should allow a password-complete active teacher: %',v_result;
  END IF;

  v_result := public.rpc_ai_execution_authorize(
    'token-pw-required','get_health_profile','rpc_get_health_profile','health.view',
    'G1',NULL,true,'cfm-test',repeat('a',64),'ai_confirm_test'
  );
  IF v_result->>'error' IS DISTINCT FROM 'invalid_session' THEN
    RAISE EXCEPTION 'Confirmed execution authorization must reject a session requiring password change: %',v_result;
  END IF;

  v_result := private.rpc_ai_registry_lookup('token-pw-required','get_students');
  IF v_result->>'error' IS DISTINCT FROM 'teacher_session_invalid' THEN
    RAISE EXCEPTION 'Canonical registry lookup must reject a session requiring password change: %',v_result;
  END IF;

  v_result := private.rpc_ai_registry_lookup('token-teacher-a','get_students');
  IF v_result->>'ok' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'Canonical registry lookup should accept a password-complete teacher: %',v_result;
  END IF;

  v_result := public.rpc_get_subjects('token-teacher-a');
  IF v_result->>'ok' IS DISTINCT FROM 'true'
     OR jsonb_array_length(v_result->'rows')<>1
     OR v_result->'rows'->0->>'subject_color' IS DISTINCT FROM 'blue' THEN
    RAISE EXCEPTION 'Academic subjects response or compatibility fields failed: %',v_result;
  END IF;

  v_result := public.rpc_get_terms('token-teacher-a');
  IF v_result->>'ok' IS DISTINCT FROM 'true'
     OR jsonb_array_length(v_result->'rows')<>1
     OR v_result->'rows'->0->>'notes' IS DISTINCT FROM 'A-only note' THEN
    RAISE EXCEPTION 'Academic terms response or compatibility fields failed: %',v_result;
  END IF;

  v_result := public.rpc_get_attendance_audit('token-teacher-a');
  IF v_result->>'error' IS DISTINCT FROM 'permission_denied' THEN
    RAISE EXCEPTION 'Teacher must not read administrative attendance audit: %',v_result;
  END IF;

  v_result := public.rpc_get_attendance_audit('token-admin-a');
  IF v_result->>'ok' IS DISTINCT FROM 'true'
     OR jsonb_array_length(v_result->'rows')<>1
     OR v_result->'rows'->0->>'class' IS DISTINCT FROM 'G1' THEN
    RAISE EXCEPTION 'Admin attendance audit read failed or crossed tenant boundary: %',v_result;
  END IF;

  v_result := public.rpc_get_attendance_audit('token-admin-b');
  IF v_result->>'ok' IS DISTINCT FROM 'true'
     OR jsonb_array_length(v_result->'rows')<>1
     OR v_result->'rows'->0->>'class' IS DISTINCT FROM 'G2' THEN
    RAISE EXCEPTION 'School B audit read failed or crossed tenant boundary: %',v_result;
  END IF;
END
$mapping$;

UPDATE public.schools SET status='suspended' WHERE school_id='school-a';

DO $suspended$
DECLARE
  v_result jsonb;
BEGIN
  v_result := public.rpc_get_subjects('token-teacher-a');
  IF v_result->>'error' IS DISTINCT FROM 'invalid_session' THEN
    RAISE EXCEPTION 'Suspended school must not read academic catalog: %',v_result;
  END IF;

  v_result := public.rpc_get_attendance_audit('token-admin-a');
  IF v_result->>'error' IS DISTINCT FROM 'invalid_session' THEN
    RAISE EXCEPTION 'Suspended school must not read attendance audit: %',v_result;
  END IF;
END
$suspended$;

SELECT 'PASS: AI registry fail-closed mapping, explicit academic/audit permissions, role gate, tenant isolation, and payload compatibility' AS result;

ROLLBACK;
