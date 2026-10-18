\set ON_ERROR_STOP on

-- Isolated PostgreSQL runtime test for Admissions photo-upload authorization.
-- This database is disposable CI infrastructure, never the production project.

DO $roles$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN CREATE ROLE anon NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN CREATE ROLE authenticated NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN CREATE ROLE service_role NOLOGIN; END IF;
END;
$roles$;

CREATE SCHEMA IF NOT EXISTS private;
CREATE TABLE public.schools (
  school_id text PRIMARY KEY,
  status text NOT NULL
);
CREATE TABLE public.teachers (
  teacher_id text PRIMARY KEY,
  school_id text NOT NULL REFERENCES public.schools(school_id),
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
CREATE TABLE public.admissions (
  id bigint PRIMARY KEY,
  school_id text NOT NULL REFERENCES public.schools(school_id)
);

CREATE OR REPLACE FUNCTION private.web_has_permission(
  p_session_token text, p_permission_key text, p_class_name text, p_subject_id bigint
) RETURNS boolean
LANGUAGE sql STABLE AS $function$
  SELECT p_permission_key = 'admissions.manage'
     AND p_session_token IN (
       'session-admin-a', 'session-admin-b', 'session-expired',
       'session-inactive-teacher', 'session-inactive-school'
     );
$function$;

INSERT INTO public.schools (school_id, status) VALUES
  ('school-a', 'active'),
  ('school-b', 'active'),
  ('school-inactive', 'inactive');
INSERT INTO public.teachers (teacher_id, school_id, role, status) VALUES
  ('teacher-a', 'school-a', 'admin', 'active'),
  ('teacher-b', 'school-b', 'admin', 'active'),
  ('teacher-inactive', 'school-a', 'admin', 'inactive'),
  ('teacher-school-inactive', 'school-inactive', 'admin', 'active');
INSERT INTO public.app_web_sessions (session_token, teacher_id, school_id, role, expires_at) VALUES
  ('session-admin-a', 'teacher-a', 'school-a', 'admin', now() + interval '1 hour'),
  ('session-admin-b', 'teacher-b', 'school-b', 'admin', now() + interval '1 hour'),
  ('session-expired', 'teacher-a', 'school-a', 'admin', now() - interval '1 minute'),
  ('session-inactive-teacher', 'teacher-inactive', 'school-a', 'admin', now() + interval '1 hour'),
  ('session-inactive-school', 'teacher-school-inactive', 'school-inactive', 'admin', now() + interval '1 hour');
INSERT INTO public.admissions (id, school_id) VALUES (101, 'school-a'), (202, 'school-b');

\ir ../../supabase/migrations/20261018110000_harden_admission_photo_upload.sql

DO $assertions$
DECLARE
  result jsonb;
BEGIN
  result := public.rpc_authorize_admission_photo_upload('session-admin-a', 101);
  IF result->>'ok' <> 'true' OR result->>'school_id' <> 'school-a' OR result->>'admission_id' <> '101' THEN
    RAISE EXCEPTION 'authorized school admin should upload a photo for their own admission: %', result;
  END IF;

  result := public.rpc_authorize_admission_photo_upload('session-admin-b', 101);
  IF result->>'ok' <> 'false' OR result->>'error' <> 'admission_not_found' THEN
    RAISE EXCEPTION 'cross-school admission upload must be denied without leaking admission details: %', result;
  END IF;

  result := public.rpc_authorize_admission_photo_upload('session-no-permission', 101);
  IF result->>'ok' <> 'false' OR result->>'error' <> 'permission_denied' THEN
    RAISE EXCEPTION 'session without admissions.manage must be denied: %', result;
  END IF;

  result := public.rpc_authorize_admission_photo_upload('session-expired', 101);
  IF result->>'ok' <> 'false' OR result->>'error' <> 'invalid_session' THEN
    RAISE EXCEPTION 'expired sessions must be denied: %', result;
  END IF;

  result := public.rpc_authorize_admission_photo_upload('session-inactive-teacher', 101);
  IF result->>'ok' <> 'false' OR result->>'error' <> 'invalid_session' THEN
    RAISE EXCEPTION 'inactive teachers must be denied: %', result;
  END IF;

  result := public.rpc_authorize_admission_photo_upload('session-inactive-school', 101);
  IF result->>'ok' <> 'false' OR result->>'error' <> 'invalid_session' THEN
    RAISE EXCEPTION 'inactive schools must be denied: %', result;
  END IF;

  result := public.rpc_authorize_admission_photo_upload('session-admin-a', 0);
  IF result->>'ok' <> 'false' OR result->>'error' <> 'invalid_parameters' THEN
    RAISE EXCEPTION 'invalid admission identifiers must be rejected: %', result;
  END IF;

  IF has_function_privilege('anon', 'public.rpc_authorize_admission_photo_upload(text,bigint)', 'EXECUTE')
     OR has_function_privilege('authenticated', 'public.rpc_authorize_admission_photo_upload(text,bigint)', 'EXECUTE') THEN
    RAISE EXCEPTION 'browser roles must not execute the internal authorization RPC directly';
  END IF;
  IF NOT has_function_privilege('service_role', 'public.rpc_authorize_admission_photo_upload(text,bigint)', 'EXECUTE') THEN
    RAISE EXCEPTION 'service_role must execute the authorization RPC from the trusted Edge Function';
  END IF;
END;
$assertions$;

DO $completion$
BEGIN
  RAISE NOTICE 'Admissions photo authorization runtime tests passed';
END;
$completion$;
