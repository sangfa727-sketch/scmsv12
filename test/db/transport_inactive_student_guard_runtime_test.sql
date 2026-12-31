-- Isolated runtime test for inactive-student transport assignment protection.
\set ON_ERROR_STOP on

CREATE ROLE anon;
CREATE ROLE authenticated;
CREATE ROLE service_role;

CREATE SCHEMA private;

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
  expires_at timestamptz NOT NULL
);

CREATE TABLE public.students (
  student_id text PRIMARY KEY,
  school_id text NOT NULL,
  status text,
  class text
);

CREATE TABLE public.transport_routes (
  id bigint PRIMARY KEY,
  school_id text NOT NULL
);

CREATE TABLE public.student_transport (
  student_id text PRIMARY KEY,
  school_id text NOT NULL,
  route_id bigint NOT NULL,
  pickup_stop text,
  pickup_time time,
  dropoff_time time,
  notes text
);

CREATE OR REPLACE FUNCTION private.web_has_student_permission(
  p_session_token text,
  p_permission_key text,
  p_student_id text
) RETURNS boolean
LANGUAGE sql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
  SELECT p_permission_key = 'students.edit'
     AND p_session_token IN ('valid-admin-a', 'valid-teacher-a', 'valid-admin-b');
$function$;

INSERT INTO public.teachers (teacher_id, school_id, role, status) VALUES
  ('admin-a', 'school-a', 'admin', 'active'),
  ('teacher-a', 'school-a', 'teacher', 'active'),
  ('admin-b', 'school-b', 'admin', 'active');

INSERT INTO public.app_web_sessions (session_token, teacher_id, school_id, role, expires_at) VALUES
  ('valid-admin-a', 'admin-a', 'school-a', 'admin', now() + interval '1 hour'),
  ('valid-teacher-a', 'teacher-a', 'school-a', 'teacher', now() + interval '1 hour'),
  ('valid-admin-b', 'admin-b', 'school-b', 'admin', now() + interval '1 hour'),
  ('expired-admin-a', 'admin-a', 'school-a', 'admin', now() - interval '1 hour'),
  ('no-permission-a', 'admin-a', 'school-a', 'admin', now() + interval '1 hour');

INSERT INTO public.students (student_id, school_id, status, class) VALUES
  ('active-a', 'school-a', 'Active', 'Grade 1'),
  ('inactive-a', 'school-a', 'Inactive', 'Grade 1'),
  ('active-no-permission', 'school-a', 'Active', 'Grade 1'),
  ('active-b', 'school-b', 'Active', 'Grade 2');

INSERT INTO public.transport_routes (id, school_id) VALUES
  (101, 'school-a'),
  (202, 'school-b');

\ir ../../supabase/migrations/20261231210000_transport_inactive_student_guard.sql

DO $assert_transport_inactive_student_guard$
DECLARE
  result jsonb;
BEGIN
  result := public.rpc_assign_student_transport(
    'valid-admin-a', 'inactive-a', 101, 'Gate A', NULL, NULL, 'archived'
  );
  IF result->>'error' IS DISTINCT FROM 'student_not_active' THEN
    RAISE EXCEPTION 'Inactive Student assignment was not blocked: %', result;
  END IF;
  IF EXISTS (SELECT 1 FROM public.student_transport WHERE student_id = 'inactive-a') THEN
    RAISE EXCEPTION 'Inactive Student received a transport assignment';
  END IF;

  result := public.rpc_assign_student_transport(
    'valid-admin-a', 'active-a', 101, 'Gate A', '07:30', '14:30', 'valid assignment'
  );
  IF COALESCE((result->>'ok')::boolean, false) IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Active Student assignment failed: %', result;
  END IF;

  UPDATE public.students SET status = 'Inactive' WHERE student_id = 'active-a';
  result := public.rpc_assign_student_transport(
    'valid-admin-a', 'active-a', 101, 'Gate B', NULL, NULL, 'must not overwrite'
  );
  IF result->>'error' IS DISTINCT FROM 'student_not_active' THEN
    RAISE EXCEPTION 'Inactive Student assignment update was not blocked: %', result;
  END IF;
  IF (SELECT pickup_stop FROM public.student_transport WHERE student_id = 'active-a') IS DISTINCT FROM 'Gate A' THEN
    RAISE EXCEPTION 'Blocked update modified existing assignment history';
  END IF;

  result := public.rpc_assign_student_transport(
    'valid-admin-a', 'active-b', 101, NULL, NULL, NULL, NULL
  );
  IF result->>'error' IS DISTINCT FROM 'student_not_found' THEN
    RAISE EXCEPTION 'Cross-school Student was not rejected: %', result;
  END IF;

  result := public.rpc_assign_student_transport(
    'valid-admin-a', 'active-a', 202, NULL, NULL, NULL, NULL
  );
  IF result->>'error' IS DISTINCT FROM 'student_not_active' THEN
    RAISE EXCEPTION 'Inactive Student status check should precede route mutation: %', result;
  END IF;

  result := public.rpc_assign_student_transport(
    'valid-admin-b', 'active-b', 202, NULL, NULL, NULL, NULL
  );
  IF COALESCE((result->>'ok')::boolean, false) IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'School B own Student assignment failed: %', result;
  END IF;

  result := public.rpc_assign_student_transport(
    'expired-admin-a', 'active-a', 101, NULL, NULL, NULL, NULL
  );
  IF result->>'error' IS DISTINCT FROM 'invalid_session' THEN
    RAISE EXCEPTION 'Expired session was accepted: %', result;
  END IF;

  result := public.rpc_assign_student_transport(
    'no-permission-a', 'active-no-permission', 101, NULL, NULL, NULL, NULL
  );
  IF result->>'error' IS DISTINCT FROM 'permission_denied' THEN
    RAISE EXCEPTION 'Missing Student edit permission was accepted: %', result;
  END IF;

  IF NOT has_function_privilege('anon', 'public.rpc_assign_student_transport(text,text,bigint,text,time without time zone,time without time zone,text)', 'EXECUTE')
     OR NOT has_function_privilege('authenticated', 'public.rpc_assign_student_transport(text,text,bigint,text,time without time zone,time without time zone,text)', 'EXECUTE')
     OR NOT has_function_privilege('service_role', 'public.rpc_assign_student_transport(text,text,bigint,text,time without time zone,time without time zone,text)', 'EXECUTE') THEN
    RAISE EXCEPTION 'RPC execute grants were not preserved';
  END IF;
  IF EXISTS (
    SELECT 1
      FROM pg_proc p
      CROSS JOIN LATERAL aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) AS acl
     WHERE p.oid = 'public.rpc_assign_student_transport(text,text,bigint,text,time without time zone,time without time zone,text)'::regprocedure
       AND acl.grantee = 0
       AND acl.privilege_type = 'EXECUTE'
  ) THEN
    RAISE EXCEPTION 'PUBLIC still has RPC execute privilege';
  END IF;
END
$assert_transport_inactive_student_guard$;

SELECT 'PASS: transport assignment rejects inactive students, preserves existing assignments, and enforces session/tenant/permission boundaries' AS result;
