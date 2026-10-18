\set ON_ERROR_STOP on

-- Isolated runtime test for signed Admissions photo-read authorization.
DO $roles$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN CREATE ROLE anon NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN CREATE ROLE authenticated NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN CREATE ROLE service_role NOLOGIN; END IF;
END;
$roles$;

CREATE SCHEMA IF NOT EXISTS private;
CREATE TABLE public.schools (school_id text PRIMARY KEY, status text NOT NULL);
CREATE TABLE public.teachers (
  teacher_id text PRIMARY KEY, school_id text NOT NULL REFERENCES public.schools(school_id),
  role text NOT NULL, status text NOT NULL
);
CREATE TABLE public.app_web_sessions (
  session_token text PRIMARY KEY, teacher_id text NOT NULL, school_id text NOT NULL,
  role text NOT NULL, expires_at timestamptz NOT NULL
);
CREATE TABLE public.admissions (
  id bigint PRIMARY KEY, school_id text NOT NULL REFERENCES public.schools(school_id),
  applicant_photo_url text
);
CREATE OR REPLACE FUNCTION private.web_has_permission(
  p_session_token text, p_permission_key text, p_class_name text, p_subject_id bigint
) RETURNS boolean LANGUAGE sql STABLE AS $function$
  SELECT p_permission_key = 'admissions.view'
     AND p_session_token IN ('session-a', 'session-b', 'session-expired', 'session-inactive-teacher', 'session-inactive-school');
$function$;

INSERT INTO public.schools VALUES ('school-a','active'), ('school-b','active'), ('school-inactive','inactive');
INSERT INTO public.teachers VALUES
 ('teacher-a','school-a','admin','active'),
 ('teacher-b','school-b','admin','active'),
 ('teacher-inactive','school-a','admin','inactive'),
 ('teacher-inactive-school','school-inactive','admin','active');
INSERT INTO public.app_web_sessions VALUES
 ('session-a','teacher-a','school-a','admin',now()+interval '1 hour'),
 ('session-b','teacher-b','school-b','admin',now()+interval '1 hour'),
 ('session-expired','teacher-a','school-a','admin',now()-interval '1 minute'),
 ('session-inactive-teacher','teacher-inactive','school-a','admin',now()+interval '1 hour'),
 ('session-inactive-school','teacher-inactive-school','school-inactive','admin',now()+interval '1 hour'),
 ('session-no-permission','teacher-a','school-a','admin',now()+interval '1 hour');
INSERT INTO public.admissions VALUES
 (101,'school-a','https://example.supabase.co/storage/v1/object/public/student-photos/school-a/admissions/101/123e4567-e89b-12d3-a456-426614174000.jpg'),
 (102,'school-a','https://example.supabase.co/storage/v1/object/public/student-photos/school-a/admissions/102-mxyz.jpg'),
 (202,'school-b','https://example.supabase.co/storage/v1/object/public/student-photos/school-b/admissions/202/123e4567-e89b-12d3-a456-426614174000.jpg'),
 (103,'school-a','https://example.supabase.co/storage/v1/object/public/student-photos/school-a/admissions/101/../../foreign.jpg');

\ir ../../supabase/migrations/20261018130000_authorize_admission_photo_reads.sql

DO $assertions$
DECLARE result jsonb;
BEGIN
  result := public.rpc_authorize_admission_photo_read('session-a', 101);
  IF result->>'ok' <> 'true' OR result->>'object_path' <> 'school-a/admissions/101/123e4567-e89b-12d3-a456-426614174000.jpg' THEN
    RAISE EXCEPTION 'authorized same-school read should accept canonical new path: %', result;
  END IF;

  result := public.rpc_authorize_admission_photo_read('session-a', 102);
  IF result->>'ok' <> 'true' OR result->>'object_path' <> 'school-a/admissions/102-mxyz.jpg' THEN
    RAISE EXCEPTION 'legacy Admissions photo paths must remain readable: %', result;
  END IF;

  result := public.rpc_authorize_admission_photo_read('session-a', 202);
  IF result->>'ok' <> 'false' OR result->>'error' <> 'admission_not_found' THEN
    RAISE EXCEPTION 'cross-school admission must be denied: %', result;
  END IF;

  result := public.rpc_authorize_admission_photo_read('session-expired', 101);
  IF result->>'ok' <> 'false' OR result->>'error' <> 'invalid_session' THEN
    RAISE EXCEPTION 'expired session must be denied: %', result;
  END IF;

  result := public.rpc_authorize_admission_photo_read('session-inactive-teacher', 101);
  IF result->>'ok' <> 'false' OR result->>'error' <> 'invalid_session' THEN
    RAISE EXCEPTION 'inactive teacher must be denied: %', result;
  END IF;

  result := public.rpc_authorize_admission_photo_read('session-inactive-school', 101);
  IF result->>'ok' <> 'false' OR result->>'error' <> 'invalid_session' THEN
    RAISE EXCEPTION 'inactive school must be denied: %', result;
  END IF;

  result := public.rpc_authorize_admission_photo_read('session-no-permission', 101);
  IF result->>'ok' <> 'false' OR result->>'error' <> 'permission_denied' THEN
    RAISE EXCEPTION 'missing admissions.view permission must be denied: %', result;
  END IF;

  result := public.rpc_authorize_admission_photo_read('session-a', 103);
  IF result->>'ok' <> 'false' OR result->>'error' <> 'photo_not_available' THEN
    RAISE EXCEPTION 'traversal path must be rejected: %', result;
  END IF;

  IF has_function_privilege('anon', 'public.rpc_authorize_admission_photo_read(text,bigint)', 'EXECUTE')
     OR has_function_privilege('authenticated', 'public.rpc_authorize_admission_photo_read(text,bigint)', 'EXECUTE') THEN
    RAISE EXCEPTION 'browser roles must not directly execute internal authorization RPC';
  END IF;
  IF NOT has_function_privilege('service_role', 'public.rpc_authorize_admission_photo_read(text,bigint)', 'EXECUTE') THEN
    RAISE EXCEPTION 'service_role must execute internal authorization RPC';
  END IF;
  RAISE NOTICE 'Admissions photo-read authorization runtime assertions passed';
END;
$assertions$;
