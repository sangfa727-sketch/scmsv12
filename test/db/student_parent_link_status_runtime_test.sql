\set ON_ERROR_STOP on

CREATE SCHEMA IF NOT EXISTS private;
DO $roles$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN CREATE ROLE anon NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN CREATE ROLE authenticated NOLOGIN; END IF;
END
$roles$;

CREATE TABLE public.schools (
  school_id text PRIMARY KEY,
  status text NOT NULL
);
CREATE TABLE public.teachers (
  teacher_id text PRIMARY KEY,
  school_id text NOT NULL,
  telegram_id text,
  role text NOT NULL,
  status text NOT NULL
);
CREATE TABLE public.app_web_sessions (
  session_token text PRIMARY KEY,
  teacher_id text NOT NULL,
  school_id text NOT NULL,
  role text NOT NULL,
  expires_at timestamptz NOT NULL
);
CREATE TABLE public.app_sessions (
  token text PRIMARY KEY,
  teacher_id text NOT NULL,
  school_id text NOT NULL,
  telegram_id text,
  status text NOT NULL
);
CREATE TABLE public.students (
  student_id text PRIMARY KEY,
  school_id text NOT NULL,
  class text,
  status text NOT NULL,
  parent_tg_id text,
  parent_name text
);
CREATE TABLE public.teacher_class_assignments (
  school_id text NOT NULL,
  teacher_id text NOT NULL,
  class_name text NOT NULL,
  is_active boolean NOT NULL DEFAULT true
);

CREATE OR REPLACE FUNCTION private.web_has_student_permission(
  p_session_token text, p_permission_key text, p_student_id text
) RETURNS boolean
LANGUAGE sql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  SELECT EXISTS (
    SELECT 1
      FROM public.app_web_sessions ws
      JOIN public.teachers t
        ON t.teacher_id = ws.teacher_id
       AND t.school_id = ws.school_id
       AND t.role = ws.role
       AND lower(t.status) = 'active'
      JOIN public.schools sc
        ON sc.school_id = ws.school_id
       AND lower(sc.status) = 'active'
      JOIN public.students st
        ON st.student_id = p_student_id
       AND st.school_id = ws.school_id
       AND st.status = 'active'
     WHERE ws.session_token = p_session_token
       AND ws.expires_at > now()
       AND p_permission_key = 'students.view'
       AND (
         lower(t.role) IN ('admin','super_admin','school_coordinator','administrative_assistant')
         OR (
           lower(t.role) IN ('teacher','senior_teacher','assistant_teacher')
           AND EXISTS (
             SELECT 1 FROM public.teacher_class_assignments a
              WHERE a.school_id = ws.school_id
                AND a.teacher_id = ws.teacher_id
                AND a.class_name = trim(st.class)
                AND a.is_active = true
           )
         )
       )
  );
$function$;

INSERT INTO public.schools(school_id,status) VALUES ('school-a','active'),('school-b','active');
INSERT INTO public.teachers(teacher_id,school_id,telegram_id,role,status) VALUES
 ('admin-a','school-a','tg-admin-a','admin','active'),
 ('teacher-a','school-a','tg-teacher-a','teacher','active'),
 ('admin-b','school-b','tg-admin-b','admin','active');
INSERT INTO public.app_web_sessions(session_token,teacher_id,school_id,role,expires_at) VALUES
 ('web-admin-a','admin-a','school-a','admin',now()+interval '1 day'),
 ('web-expired','admin-a','school-a','admin',now()-interval '1 minute'),
 ('web-teacher-a','teacher-a','school-a','teacher',now()+interval '1 day');
INSERT INTO public.app_sessions(token,teacher_id,school_id,telegram_id,status) VALUES
 ('native-admin-a-token-12345678901234567890','admin-a','school-a','tg-admin-a','linked'),
 ('native-teacher-a-token-12345678901234567890','teacher-a','school-a','tg-teacher-a','linked'),
 ('native-admin-b-token-12345678901234567890','admin-b','school-b','tg-admin-b','linked');
INSERT INTO public.students(student_id,school_id,class,status,parent_tg_id,parent_name) VALUES
 ('student-a','school-a','G1','active','tg-parent-a','Parent A'),
 ('student-a-g2','school-a','G2','active','tg-parent-a2','Parent A2'),
 ('student-b','school-b','G1','active','tg-parent-b','Parent B'),
 ('student-inactive','school-a','G1','inactive','tg-parent-inactive','Inactive Parent');
INSERT INTO public.teacher_class_assignments(school_id,teacher_id,class_name) VALUES
 ('school-a','teacher-a','G1');

\i supabase/migrations/20261018160000_secure_student_parent_link_status_rpc.sql

DO $test$
DECLARE
  result jsonb;
BEGIN
  result := public.rpc_get_student_parent_link_status('web-admin-a', NULL, 'student-a');
  IF result->>'ok' IS DISTINCT FROM 'true' OR result->>'parent_tg_id' IS DISTINCT FROM 'tg-parent-a' THEN
    RAISE EXCEPTION 'valid web session should resolve same-school parent link: %', result;
  END IF;
  IF result ?| ARRAY['school_id','class','student_id'] THEN
    RAISE EXCEPTION 'parent link RPC returned unnecessary student fields: %', result;
  END IF;

  result := public.rpc_get_student_parent_link_status('web-admin-a', NULL, 'student-inactive');
  IF result->>'ok' IS DISTINCT FROM 'false'
     OR result ? 'parent_tg_id'
     OR result ? 'parent_name' THEN
    RAISE EXCEPTION 'inactive student parent link was exposed: %', result;
  END IF;

  result := public.rpc_get_student_parent_link_status('web-admin-a', NULL, 'student-b');
  IF result->>'error' IS DISTINCT FROM 'permission_denied' THEN
    RAISE EXCEPTION 'web session crossed school boundary: %', result;
  END IF;

  result := public.rpc_get_student_parent_link_status('web-expired', NULL, 'student-a');
  IF result->>'error' IS DISTINCT FROM 'invalid_session' THEN
    RAISE EXCEPTION 'expired web session was accepted: %', result;
  END IF;

  result := public.rpc_get_student_parent_link_status(NULL, 'native-admin-a-token-12345678901234567890', 'student-a');
  IF result->>'ok' IS DISTINCT FROM 'true' OR result->>'parent_tg_id' IS DISTINCT FROM 'tg-parent-a' THEN
    RAISE EXCEPTION 'valid native admin session should resolve same-school parent link: %', result;
  END IF;

  result := public.rpc_get_student_parent_link_status(NULL, 'native-admin-a-token-12345678901234567890', 'student-b');
  IF result->>'error' IS DISTINCT FROM 'not_found' THEN
    RAISE EXCEPTION 'native session exposed cross-school parent link: %', result;
  END IF;

  result := public.rpc_get_student_parent_link_status(NULL, 'native-teacher-a-token-12345678901234567890', 'student-a');
  IF result->>'ok' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'assigned native teacher should resolve assigned class parent link: %', result;
  END IF;

  result := public.rpc_get_student_parent_link_status(NULL, 'native-teacher-a-token-12345678901234567890', 'student-a-g2');
  IF result->>'error' IS DISTINCT FROM 'not_found' THEN
    RAISE EXCEPTION 'native teacher crossed class assignment boundary: %', result;
  END IF;

  result := public.rpc_get_student_parent_link_status('web-admin-a', 'native-admin-a-token-12345678901234567890', 'student-a');
  IF result->>'error' IS DISTINCT FROM 'invalid_session' THEN
    RAISE EXCEPTION 'RPC accepted two authentication mechanisms simultaneously: %', result;
  END IF;

  result := public.rpc_get_student_parent_link_status(NULL, 'bad-token', 'student-a');
  IF result->>'error' IS DISTINCT FROM 'invalid_session' THEN
    RAISE EXCEPTION 'invalid native session was accepted: %', result;
  END IF;

  result := public.rpc_get_student_parent_link_status('web-admin-a', NULL, ' ');
  IF result->>'error' IS DISTINCT FROM 'student_id_required' THEN
    RAISE EXCEPTION 'blank student ID was accepted: %', result;
  END IF;

  INSERT INTO public.app_web_sessions(session_token,teacher_id,school_id,role,expires_at)
  VALUES ('web-stale-role','admin-a','school-a','super_admin',now()+interval '1 day');
  result := public.rpc_get_student_parent_link_status('web-stale-role', NULL, 'student-a');
  IF result->>'error' IS DISTINCT FROM 'invalid_session' THEN
    RAISE EXCEPTION 'stale role-bound web session was accepted: %', result;
  END IF;

  UPDATE public.teacher_class_assignments SET is_active = false WHERE teacher_id = 'teacher-a';
  result := public.rpc_get_student_parent_link_status(NULL, 'native-teacher-a-token-12345678901234567890', 'student-a');
  IF result->>'error' IS DISTINCT FROM 'not_found' THEN
    RAISE EXCEPTION 'revoked class assignment still exposed parent link: %', result;
  END IF;
  UPDATE public.teacher_class_assignments SET is_active = true WHERE teacher_id = 'teacher-a';

  UPDATE public.schools SET status = 'inactive' WHERE school_id = 'school-b';
  result := public.rpc_get_student_parent_link_status(NULL, 'native-admin-b-token-12345678901234567890', 'student-b');
  IF result->>'error' IS DISTINCT FROM 'invalid_session' THEN
    RAISE EXCEPTION 'inactive school native session was accepted: %', result;
  END IF;

  IF NOT has_function_privilege('anon', 'public.rpc_get_student_parent_link_status(text,text,text)', 'EXECUTE') THEN
    RAISE EXCEPTION 'anon must be able to invoke the scoped RPC through PostgREST';
  END IF;
  IF has_table_privilege('anon', 'public.students', 'SELECT') THEN
    RAISE EXCEPTION 'anon gained direct students table read privilege';
  END IF;
END
$test$;

SELECT 'student parent link status RPC runtime tests passed' AS result;
