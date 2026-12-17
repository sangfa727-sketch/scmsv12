\set ON_ERROR_STOP on
BEGIN;

CREATE SCHEMA IF NOT EXISTS private;
CREATE TABLE public.teachers (
  teacher_id text PRIMARY KEY, school_id text NOT NULL, role text NOT NULL,
  status text NOT NULL, must_change_password boolean NOT NULL DEFAULT false
);
CREATE TABLE public.app_web_sessions (
  session_token text PRIMARY KEY, teacher_id text NOT NULL, school_id text NOT NULL,
  role text NOT NULL, expires_at timestamptz NOT NULL
);
CREATE TABLE public.monthly_summary (
  id bigint PRIMARY KEY, year_month text NOT NULL, student_id text NOT NULL,
  name_en text NOT NULL, class text NOT NULL, school_id text NOT NULL
);

CREATE OR REPLACE FUNCTION private.web_has_permission(
  p_session_token text, p_permission_key text, p_class_name text DEFAULT NULL,
  p_subject_id bigint DEFAULT NULL
) RETURNS boolean LANGUAGE sql STABLE AS $$
  SELECT CASE
    WHEN p_permission_key <> 'report_card.view' THEN false
    WHEN p_session_token = 'admin-session' THEN true
    WHEN p_session_token = 'teacher-session' AND p_class_name = 'Class A' THEN true
    ELSE false
  END;
$$;

INSERT INTO public.teachers VALUES
  ('teacher-1','school-1','teacher','active',false),
  ('admin-1','school-1','admin','active',false),
  ('unknown-1','school-1','parent','active',false);
INSERT INTO public.app_web_sessions VALUES
  ('teacher-session','teacher-1','school-1','teacher',now()+interval '1 day'),
  ('admin-session','admin-1','school-1','admin',now()+interval '1 day'),
  ('unknown-session','unknown-1','school-1','parent',now()+interval '1 day'),
  ('expired-session','teacher-1','school-1','teacher',now()-interval '1 day');
INSERT INTO public.monthly_summary VALUES
  (1,to_char(current_date,'YYYY-MM'),'S-A','Student A','Class A','school-1'),
  (2,to_char(current_date,'YYYY-MM'),'S-B','Student B','Class B','school-1'),
  (3,to_char(current_date,'YYYY-MM'),'S-X','Other School','Class X','school-2');

\ir ../../supabase/migrations/20261218110000_monthly_summary_class_scope.sql

DO $assertions$
DECLARE v_result jsonb;
BEGIN
  v_result := public.rpc_get_monthly_summary('teacher-session',to_char(current_date,'YYYY-MM'));
  IF jsonb_array_length(v_result->'rows') <> 1
     OR v_result->'rows'->0->>'class' <> 'Class A' THEN
    RAISE EXCEPTION 'teacher monthly summary must contain assigned class only: %',v_result;
  END IF;

  v_result := public.rpc_get_monthly_summary('admin-session',to_char(current_date,'YYYY-MM'));
  IF jsonb_array_length(v_result->'rows') <> 2 THEN
    RAISE EXCEPTION 'admin must see all monthly summary rows in own school only: %',v_result;
  END IF;

  v_result := public.rpc_get_monthly_summary('unknown-session',to_char(current_date,'YYYY-MM'));
  IF jsonb_array_length(v_result->'rows') <> 0 THEN
    RAISE EXCEPTION 'unknown role must fail closed: %',v_result;
  END IF;

  v_result := public.rpc_get_monthly_summary('expired-session',to_char(current_date,'YYYY-MM'));
  IF v_result->>'error' <> 'invalid_session' THEN
    RAISE EXCEPTION 'expired session must be rejected: %',v_result;
  END IF;
END
$assertions$;

ROLLBACK;
