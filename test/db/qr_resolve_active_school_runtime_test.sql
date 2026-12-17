\set ON_ERROR_STOP on

-- Isolated PostgreSQL runtime test for the public QR resolver migration.
-- Synthetic fixture only; this test never connects to Production.

DO $roles$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
    CREATE ROLE anon NOLOGIN;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
    CREATE ROLE authenticated NOLOGIN;
  END IF;
END
$roles$;

CREATE TABLE public.schools (
  school_id text PRIMARY KEY,
  school_name text NOT NULL,
  status text NOT NULL
);

CREATE TABLE public.students (
  student_id text PRIMARY KEY,
  school_id text NOT NULL REFERENCES public.schools(school_id),
  name_en text,
  name_local text,
  class text,
  status text NOT NULL,
  qr_token text NOT NULL UNIQUE,
  photo_url text
);

INSERT INTO public.schools (school_id, school_name, status) VALUES
  ('school-active', 'Active School', '  Active  '),
  ('school-inactive', 'Inactive School', 'inactive');

INSERT INTO public.students
  (student_id, school_id, name_en, name_local, class, status, qr_token, photo_url)
VALUES
  ('student-active', 'school-active', 'Student Active', 'ကျောင်းသား', 'Grade 1',
   'Active', 'qr-active-token', 'https://example.invalid/public-photo.jpg'),
  ('student-inactive-school', 'school-inactive', 'Student Inactive School', NULL,
   'Grade 1', 'Active', 'qr-inactive-school-token', NULL),
  ('student-inactive', 'school-active', 'Student Inactive', NULL, 'Grade 1',
   'Inactive', 'qr-inactive-student-token', NULL);

-- Seed the pre-migration public RPC ACL so CREATE OR REPLACE must preserve it.
CREATE FUNCTION public.rpc_qr_resolve(p_qr_token text)
RETURNS jsonb
LANGUAGE sql
AS $stub$
  SELECT jsonb_build_object('ok', false, 'error', 'stub');
$stub$;
GRANT EXECUTE ON FUNCTION public.rpc_qr_resolve(text) TO anon, authenticated;

\i supabase/migrations/20261217190000_qr_resolve_active_school_guard.sql

-- Exercise the public endpoint as the actual unauthenticated browser role.
SET ROLE anon;
DO $anon_assertions$
DECLARE
  v_result jsonb;
BEGIN
  v_result := public.rpc_qr_resolve('qr-active-token');
  IF v_result->>'ok' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'anon must resolve active school + active student: %', v_result;
  END IF;
END
$anon_assertions$;
RESET ROLE;

DO $assertions$
DECLARE
  v_result jsonb;
  v_student jsonb;
BEGIN
  v_result := public.rpc_qr_resolve('qr-active-token');
  IF v_result->>'ok' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'active school + active student must resolve: %', v_result;
  END IF;

  v_student := v_result->'student';
  IF v_student->>'student_id' IS DISTINCT FROM 'student-active'
     OR v_student->>'school_name' IS DISTINCT FROM 'Active School' THEN
    RAISE EXCEPTION 'active QR response has incorrect student/school identity: %', v_result;
  END IF;
  IF v_student ? 'photo_url' THEN
    RAISE EXCEPTION 'pre-authentication QR response must not include photo_url: %', v_result;
  END IF;
  IF (SELECT array_agg(k ORDER BY k) FROM jsonb_object_keys(v_student) AS keys(k))
       IS DISTINCT FROM ARRAY['class','name_en','name_local','school_name','student_id']::text[] THEN
    RAISE EXCEPTION 'pre-authentication QR response contains unexpected fields: %', v_result;
  END IF;

  v_result := public.rpc_qr_resolve('qr-inactive-school-token');
  IF v_result->>'ok' IS DISTINCT FROM 'false'
     OR v_result->>'error' IS DISTINCT FROM 'invalid_or_inactive' THEN
    RAISE EXCEPTION 'inactive school must be rejected: %', v_result;
  END IF;

  v_result := public.rpc_qr_resolve('qr-inactive-student-token');
  IF v_result->>'ok' IS DISTINCT FROM 'false'
     OR v_result->>'error' IS DISTINCT FROM 'invalid_or_inactive' THEN
    RAISE EXCEPTION 'inactive student must be rejected: %', v_result;
  END IF;

  v_result := public.rpc_qr_resolve('unknown-token');
  IF v_result->>'ok' IS DISTINCT FROM 'false'
     OR v_result->>'error' IS DISTINCT FROM 'invalid_or_inactive' THEN
    RAISE EXCEPTION 'unknown QR token must be rejected: %', v_result;
  END IF;

  v_result := public.rpc_qr_resolve(NULL);
  IF v_result->>'ok' IS DISTINCT FROM 'false'
     OR v_result->>'error' IS DISTINCT FROM 'missing_token' THEN
    RAISE EXCEPTION 'NULL QR token must be rejected: %', v_result;
  END IF;

  v_result := public.rpc_qr_resolve('   ');
  IF v_result->>'ok' IS DISTINCT FROM 'false'
     OR v_result->>'error' IS DISTINCT FROM 'missing_token' THEN
    RAISE EXCEPTION 'blank QR token must be rejected: %', v_result;
  END IF;

  IF NOT has_function_privilege('anon', 'public.rpc_qr_resolve(text)', 'EXECUTE')
     OR NOT has_function_privilege('authenticated', 'public.rpc_qr_resolve(text)', 'EXECUTE') THEN
    RAISE EXCEPTION 'public QR resolver must remain executable by browser roles';
  END IF;

  IF NOT EXISTS (
    SELECT 1
      FROM pg_proc p
      JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'public'
       AND p.proname = 'rpc_qr_resolve'
       AND p.prosecdef
       AND 'search_path=pg_catalog, public, pg_temp' = ANY (p.proconfig)
  ) THEN
    RAISE EXCEPTION 'QR resolver must remain SECURITY DEFINER with a pinned search_path';
  END IF;
END
$assertions$;

SELECT 'QR resolver active-school and response-minimization runtime assertions passed' AS result;
