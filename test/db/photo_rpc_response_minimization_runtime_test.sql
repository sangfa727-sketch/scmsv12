-- Disposable PostgreSQL runtime contract for the Photo Privacy response migration.
-- Applies the exact PR migration and verifies all 13 function definitions, grants,
-- SECURITY DEFINER/search_path properties, and fail-closed session behavior.
-- No production connection or production data is used.
\set ON_ERROR_STOP on

DO $roles$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN CREATE ROLE anon NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN CREATE ROLE authenticated NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN CREATE ROLE service_role NOLOGIN; END IF;
END
$roles$;

CREATE SCHEMA IF NOT EXISTS private;
CREATE SCHEMA IF NOT EXISTS extensions;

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
CREATE TABLE public.parent_sessions (
  session_token text PRIMARY KEY,
  student_id text,
  school_id text,
  expires_at timestamptz NOT NULL DEFAULT now() + interval '1 day',
  last_seen_at timestamptz
);

CREATE OR REPLACE FUNCTION private.web_has_permission(
  p_session_token text, p_permission_key text, p_class_name text, p_subject_id bigint
) RETURNS boolean LANGUAGE sql SECURITY DEFINER SET search_path = public, pg_temp
AS $helper$ SELECT true $helper$;
CREATE OR REPLACE FUNCTION private.web_has_student_permission(
  p_session_token text, p_permission_key text, p_student_id text
) RETURNS boolean LANGUAGE sql SECURITY DEFINER SET search_path = public, pg_temp
AS $helper$ SELECT true $helper$;

-- Seed matching named function signatures with restricted grants.
CREATE FUNCTION public.rpc_get_student_by_id(p_session_token text, p_student_id text) RETURNS jsonb LANGUAGE sql AS $stub$ SELECT '{}'::jsonb $stub$;
REVOKE ALL ON FUNCTION public.rpc_get_student_by_id(text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_get_student_by_id(text, text) TO service_role;

CREATE FUNCTION public.rpc_get_students(p_session_token text) RETURNS jsonb LANGUAGE sql AS $stub$ SELECT '{}'::jsonb $stub$;
REVOKE ALL ON FUNCTION public.rpc_get_students(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_get_students(text) TO service_role;

CREATE FUNCTION public.rpc_set_student_photo(p_session_token text, p_student_id text, p_photo_url text) RETURNS jsonb LANGUAGE sql AS $stub$ SELECT '{}'::jsonb $stub$;
REVOKE ALL ON FUNCTION public.rpc_set_student_photo(text, text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_set_student_photo(text, text, text) TO service_role;

CREATE FUNCTION public.rpc_get_admissions(p_session_token text, p_status text, p_class text) RETURNS jsonb LANGUAGE sql AS $stub$ SELECT '{}'::jsonb $stub$;
REVOKE ALL ON FUNCTION public.rpc_get_admissions(text, text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_get_admissions(text, text, text) TO service_role;

CREATE FUNCTION public.rpc_get_admission_detail(p_session_token text, p_id bigint) RETURNS jsonb LANGUAGE sql AS $stub$ SELECT '{}'::jsonb $stub$;
REVOKE ALL ON FUNCTION public.rpc_get_admission_detail(text, bigint) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_get_admission_detail(text, bigint) TO service_role;

CREATE FUNCTION public.rpc_create_admission(p_session_token text, p_applicant_name_en text, p_applicant_name_local text, p_date_of_birth date, p_gender text, p_desired_class text, p_parent_name text, p_parent_phone text, p_parent_email text, p_application_date date, p_source text, p_notes text) RETURNS jsonb LANGUAGE sql AS $stub$ SELECT '{}'::jsonb $stub$;
REVOKE ALL ON FUNCTION public.rpc_create_admission(text, text, text, date, text, text, text, text, text, date, text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_create_admission(text, text, text, date, text, text, text, text, text, date, text, text) TO service_role;

CREATE FUNCTION public.rpc_update_admission_status(p_session_token text, p_id bigint, p_status text, p_interview_date date, p_notes text) RETURNS jsonb LANGUAGE sql AS $stub$ SELECT '{}'::jsonb $stub$;
REVOKE ALL ON FUNCTION public.rpc_update_admission_status(text, bigint, text, date, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_update_admission_status(text, bigint, text, date, text) TO service_role;

CREATE FUNCTION public.rpc_update_admission(p_session_token text, p_id bigint, p_applicant_name_en text, p_applicant_name_local text, p_date_of_birth date, p_gender text, p_desired_class text, p_parent_name text, p_parent_phone text, p_parent_email text, p_source text, p_notes text) RETURNS jsonb LANGUAGE sql AS $stub$ SELECT '{}'::jsonb $stub$;
REVOKE ALL ON FUNCTION public.rpc_update_admission(text, bigint, text, text, date, text, text, text, text, text, text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_update_admission(text, bigint, text, text, date, text, text, text, text, text, text, text) TO service_role;

CREATE FUNCTION public.rpc_link_admission_invoice(p_session_token text, p_id bigint, p_invoice_id bigint) RETURNS jsonb LANGUAGE sql AS $stub$ SELECT '{}'::jsonb $stub$;
REVOKE ALL ON FUNCTION public.rpc_link_admission_invoice(text, bigint, bigint) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_link_admission_invoice(text, bigint, bigint) TO service_role;

CREATE FUNCTION public.rpc_set_admission_photo(p_session_token text, p_id bigint, p_photo_url text) RETURNS jsonb LANGUAGE sql AS $stub$ SELECT '{}'::jsonb $stub$;
REVOKE ALL ON FUNCTION public.rpc_set_admission_photo(text, bigint, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_set_admission_photo(text, bigint, text) TO service_role;

CREATE FUNCTION public.rpc_convert_admission_to_student(p_session_token text, p_id bigint, p_class text, p_home_color text, p_status text) RETURNS jsonb LANGUAGE sql AS $stub$ SELECT '{}'::jsonb $stub$;
REVOKE ALL ON FUNCTION public.rpc_convert_admission_to_student(text, bigint, text, text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_convert_admission_to_student(text, bigint, text, text, text) TO service_role;

CREATE FUNCTION public.rpc_parent_google_login(p_qr_token text, p_google_email text, p_device_ua text) RETURNS jsonb LANGUAGE sql AS $stub$ SELECT '{}'::jsonb $stub$;
REVOKE ALL ON FUNCTION public.rpc_parent_google_login(text, text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_parent_google_login(text, text, text) TO service_role;

CREATE FUNCTION public.rpc_parent_get_dashboard(p_session_token text) RETURNS jsonb LANGUAGE sql AS $stub$ SELECT '{}'::jsonb $stub$;
REVOKE ALL ON FUNCTION public.rpc_parent_get_dashboard(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_parent_get_dashboard(text) TO service_role;

\ir ../../supabase/migrations/20261218120000_minimize_photo_rpc_responses.sql

DO $catalog$
DECLARE
  expected text[] := ARRAY['rpc_get_student_by_id', 'rpc_get_students', 'rpc_set_student_photo', 'rpc_get_admissions', 'rpc_get_admission_detail', 'rpc_create_admission', 'rpc_update_admission_status', 'rpc_update_admission', 'rpc_link_admission_invoice', 'rpc_set_admission_photo', 'rpc_convert_admission_to_student', 'rpc_parent_google_login', 'rpc_parent_get_dashboard'];
  actual_count integer;
  bad record;
BEGIN
  SELECT count(*) INTO actual_count
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = ANY(expected);
  IF actual_count <> 13 THEN
    RAISE EXCEPTION 'Expected exactly 13 Photo Privacy RPCs, found %', actual_count;
  END IF;

  FOR bad IN
    SELECT p.proname, p.prosecdef, p.proconfig
      FROM pg_proc p
      JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'public' AND p.proname = ANY(expected)
       AND (
         p.prosecdef IS NOT TRUE
         OR NOT EXISTS (
           SELECT 1 FROM unnest(coalesce(p.proconfig, ARRAY[]::text[])) cfg
            WHERE cfg LIKE 'search_path=%'
         )
       )
  LOOP
    RAISE EXCEPTION 'RPC % lost SECURITY DEFINER or pinned search_path (prosecdef %, config %)',
      bad.proname, bad.prosecdef, bad.proconfig;
  END LOOP;

  FOR bad IN
    SELECT p.oid::regprocedure AS signature, p.proname
      FROM pg_proc p
      JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'public' AND p.proname = ANY(expected)
       AND (
         has_function_privilege('anon', p.oid, 'EXECUTE')
         OR has_function_privilege('authenticated', p.oid, 'EXECUTE')
         OR NOT has_function_privilege('service_role', p.oid, 'EXECUTE')
       )
  LOOP
    RAISE EXCEPTION 'RPC grants changed unexpectedly: %', bad.signature;
  END LOOP;

  FOR bad IN
    SELECT p.proname, pg_get_functiondef(p.oid) AS definition
      FROM pg_proc p
      JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'public' AND p.proname = ANY(expected)
       AND (
         pg_get_functiondef(p.oid) LIKE '%''photo_url''%'
         OR pg_get_functiondef(p.oid) LIKE '%''applicant_photo_url''%'
       )
  LOOP
    RAISE EXCEPTION 'RPC % still exposes a raw photo URL JSON key', bad.proname;
  END LOOP;
END
$catalog$;

DO $fail_closed$
DECLARE
  result jsonb;
BEGIN
  result := public.rpc_get_student_by_id('missing-session', 'student-a');
  IF result->>'error' IS DISTINCT FROM 'invalid_session' THEN RAISE EXCEPTION 'student detail did not reject missing session: %', result; END IF;

  result := public.rpc_get_students('missing-session');
  IF result->>'error' IS DISTINCT FROM 'invalid_session' THEN RAISE EXCEPTION 'student roster did not reject missing session: %', result; END IF;

  result := public.rpc_set_student_photo('missing-session', 'student-a', 'https://invalid.example/photo');
  IF result->>'error' IS DISTINCT FROM 'invalid_session' THEN RAISE EXCEPTION 'student photo write did not reject missing session: %', result; END IF;

  result := public.rpc_get_admissions('missing-session');
  IF result->>'error' IS DISTINCT FROM 'invalid_session' THEN RAISE EXCEPTION 'admission list did not reject missing session: %', result; END IF;

  result := public.rpc_get_admission_detail('missing-session', 1);
  IF result->>'error' IS DISTINCT FROM 'invalid_session' THEN RAISE EXCEPTION 'admission detail did not reject missing session: %', result; END IF;

  result := public.rpc_create_admission('missing-session', 'Applicant');
  IF result->>'error' IS DISTINCT FROM 'invalid_session' THEN RAISE EXCEPTION 'admission create did not reject missing session: %', result; END IF;

  result := public.rpc_update_admission_status('missing-session', 1, 'Applied');
  IF result->>'error' IS DISTINCT FROM 'invalid_session' THEN RAISE EXCEPTION 'admission status write did not reject missing session: %', result; END IF;

  result := public.rpc_update_admission('missing-session', 1);
  IF result->>'error' IS DISTINCT FROM 'invalid_session' THEN RAISE EXCEPTION 'admission update did not reject missing session: %', result; END IF;

  result := public.rpc_link_admission_invoice('missing-session', 1, 1);
  IF result->>'error' IS DISTINCT FROM 'invalid_session' THEN RAISE EXCEPTION 'invoice link did not reject missing session: %', result; END IF;

  result := public.rpc_set_admission_photo('missing-session', 1, 'https://invalid.example/photo');
  IF result->>'error' IS DISTINCT FROM 'invalid_session' THEN RAISE EXCEPTION 'admission photo write did not reject missing session: %', result; END IF;

  result := public.rpc_convert_admission_to_student('missing-session', 1);
  IF result->>'error' IS DISTINCT FROM 'invalid_session' THEN RAISE EXCEPTION 'admission conversion did not reject missing session: %', result; END IF;

  result := public.rpc_parent_google_login(NULL, NULL, NULL);
  IF result->>'error' IS DISTINCT FROM 'missing_params' THEN RAISE EXCEPTION 'parent login did not reject missing params: %', result; END IF;

  result := public.rpc_parent_get_dashboard('missing-parent-session');
  IF result->>'error' IS DISTINCT FROM 'invalid_session' THEN RAISE EXCEPTION 'parent dashboard did not reject missing session: %', result; END IF;

  IF EXISTS (
    SELECT 1
      FROM (VALUES
        (public.rpc_get_student_by_id('missing-session','student-a')),
        (public.rpc_get_students('missing-session')),
        (public.rpc_get_admissions('missing-session')),
        (public.rpc_get_admission_detail('missing-session',1)),
        (public.rpc_parent_google_login(NULL,NULL,NULL)),
        (public.rpc_parent_get_dashboard('missing-parent-session'))
      ) AS responses(payload)
     WHERE payload ? 'photo_url' OR payload ? 'applicant_photo_url'
  ) THEN
    RAISE EXCEPTION 'A denied response leaked a raw photo URL key';
  END IF;
END
$fail_closed$;

SELECT 'PASS: Photo Privacy migration applies; 13 RPCs retain restricted grants, SECURITY DEFINER, search_path, and fail-closed session behavior' AS result;
