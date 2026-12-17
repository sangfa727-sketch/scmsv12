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


-- Exercise successful read responses, not only denial paths. These fixtures are
-- intentionally minimal and isolated; they validate response contracts after
-- the migration has been applied to PostgreSQL.
CREATE TABLE public.schools (
  school_id text PRIMARY KEY,
  school_name text NOT NULL,
  status text NOT NULL
);
CREATE TABLE public.students (
  student_id text PRIMARY KEY,
  school_id text NOT NULL,
  name_mm text,
  name_en text,
  name_local text,
  class text,
  grade text,
  gender text,
  date_of_birth date,
  status text,
  photo_url text,
  house text,
  home_color text,
  parent_name text,
  parent_tg_id text,
  parent_phone text,
  parent_phone2 text,
  parent_email text,
  qr_token text,
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE public.teacher_class_assignments (
  school_id text NOT NULL,
  teacher_id text NOT NULL,
  class_name text NOT NULL,
  is_active boolean NOT NULL DEFAULT true
);
CREATE TABLE public.admissions (
  id bigint PRIMARY KEY,
  school_id text NOT NULL,
  applicant_name_en text,
  applicant_name_local text,
  date_of_birth date,
  gender text,
  desired_class text,
  parent_name text,
  parent_phone text,
  parent_email text,
  application_date date,
  status text,
  interview_date date,
  source text,
  notes text,
  converted_student_id text,
  applicant_photo_url text,
  registration_invoice_id bigint
);
CREATE OR REPLACE FUNCTION private.web_has_student_permission(
  p_session_token text, p_permission_key text, p_student_id text
) RETURNS boolean
LANGUAGE sql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $student_scope$
  SELECT EXISTS (
    SELECT 1
      FROM public.app_web_sessions s
      JOIN public.teachers t
        ON t.teacher_id = s.teacher_id
       AND t.school_id = s.school_id
       AND t.role = s.role
       AND t.status = 'active'
      JOIN public.students st
        ON st.student_id = p_student_id
       AND st.school_id = s.school_id
     WHERE s.session_token = p_session_token
       AND s.expires_at > now()
       AND p_permission_key IN ('students.view', 'students.edit')
       AND (
         s.role IN ('admin', 'super_admin', 'school_coordinator', 'administrative_assistant')
         OR (
           s.role IN ('teacher', 'senior_teacher', 'assistant_teacher')
           AND EXISTS (
             SELECT 1
               FROM public.teacher_class_assignments a
              WHERE a.school_id = s.school_id
                AND a.teacher_id = s.teacher_id
                AND a.class_name = trim(st.class)
                AND a.is_active = true
           )
         )
       )
  );
$student_scope$;

ALTER TABLE public.parent_sessions ADD COLUMN parent_email text;
ALTER TABLE public.parent_sessions ADD COLUMN device_ua text;

CREATE OR REPLACE FUNCTION extensions.gen_random_bytes(p_count integer)
RETURNS bytea LANGUAGE sql IMMUTABLE
AS $random$ SELECT decode(repeat('ab', greatest(p_count, 0)), 'hex') $random$;

INSERT INTO public.schools(school_id, school_name, status)
VALUES ('school-a', 'School A', 'active');
INSERT INTO public.teachers(teacher_id, school_id, role, status)
VALUES ('admin-a', 'school-a', 'admin', 'active');
INSERT INTO public.app_web_sessions(session_token, teacher_id, school_id, role, expires_at)
VALUES ('valid-admin-a', 'admin-a', 'school-a', 'admin', now() + interval '1 day');
INSERT INTO public.students(
  student_id, school_id, name_mm, name_en, name_local, class, grade, gender,
  date_of_birth, status, photo_url, house, home_color, parent_name,
  parent_tg_id, parent_phone, parent_phone2, parent_email, qr_token
) VALUES (
  'student-a', 'school-a', 'ကျောင်းသား', 'Student A', 'Student A Local',
  'Grade 1', '1', 'Male', DATE '2018-01-01', 'Active',
  'school-a/students/student-a/photo.jpg', 'Blue', 'blue', 'Parent A',
  'tg-parent-a', '09123456789', NULL, 'parent-a@example.test', 'qr-token-a'
);
INSERT INTO public.teachers(teacher_id, school_id, role, status)
VALUES ('teacher-a', 'school-a', 'teacher', 'active');
INSERT INTO public.app_web_sessions(session_token, teacher_id, school_id, role, expires_at)
VALUES ('valid-teacher-a', 'teacher-a', 'school-a', 'teacher', now() + interval '1 day');
INSERT INTO public.students(
  student_id, school_id, name_mm, name_en, name_local, class, grade, gender,
  date_of_birth, status, photo_url, house, home_color, parent_name,
  parent_tg_id, parent_phone, parent_phone2, parent_email, qr_token
) VALUES (
  'student-b', 'school-a', 'ကျောင်းသား B', 'Student B', 'Student B Local',
  'Grade 2', '2', 'Female', DATE '2018-02-01', 'Active',
  'school-a/students/student-b/photo.jpg', 'Red', 'red', 'Parent B',
  'tg-parent-b', '09123450000', NULL, 'parent-b@example.test', 'qr-token-b'
);
INSERT INTO public.teacher_class_assignments(school_id, teacher_id, class_name, is_active)
VALUES ('school-a', 'teacher-a', 'Grade 1', true);

INSERT INTO public.admissions(
  id, school_id, applicant_name_en, applicant_name_local, date_of_birth,
  gender, desired_class, parent_name, parent_phone, parent_email,
  application_date, status, interview_date, source, notes,
  converted_student_id, applicant_photo_url, registration_invoice_id
) VALUES (
  1, 'school-a', 'Applicant A', 'Applicant Local', DATE '2018-02-02',
  'Female', 'Grade 1', 'Guardian A', '09987654321', 'guardian-a@example.test',
  current_date, 'Applied', NULL, 'website', 'Test admission',
  NULL, 'school-a/admissions/1/photo.jpg', NULL
);

DO $success_contract$
DECLARE
  result jsonb;
  student_payload jsonb;
  admission_payload jsonb;
BEGIN
  result := public.rpc_get_student_by_id('valid-admin-a', 'student-a');
  student_payload := result->'student';
  IF result->>'ok' IS DISTINCT FROM 'true'
     OR student_payload->>'photo_source_available' IS DISTINCT FROM 'true'
     OR student_payload ? 'photo_url' THEN
    RAISE EXCEPTION 'student detail response did not minimize photo URL: %', result;
  END IF;

  result := public.rpc_get_students('valid-admin-a');
  IF result->>'ok' IS DISTINCT FROM 'true'
     OR jsonb_array_length(result->'rows') <> 2
     OR EXISTS (
       SELECT 1
         FROM jsonb_array_elements(result->'rows') AS row_item
        WHERE row_item->>'photo_source_available' IS DISTINCT FROM 'true'
           OR row_item ? 'photo_url'
     ) THEN
    RAISE EXCEPTION 'admin student roster response did not minimize photo URL: %', result;
  END IF;

  result := public.rpc_get_admissions('valid-admin-a');
  admission_payload := result->'rows'->0;
  IF result->>'ok' IS DISTINCT FROM 'true'
     OR jsonb_array_length(result->'rows') <> 1
     OR admission_payload->>'applicant_photo_available' IS DISTINCT FROM 'true'
     OR admission_payload ? 'applicant_photo_url' THEN
    RAISE EXCEPTION 'admission list response did not minimize applicant photo URL: %', result;
  END IF;

  result := public.rpc_get_admission_detail('valid-admin-a', 1);
  admission_payload := result->'admission';
  IF result->>'ok' IS DISTINCT FROM 'true'
     OR admission_payload->>'applicant_photo_available' IS DISTINCT FROM 'true'
     OR admission_payload ? 'applicant_photo_url' THEN
    RAISE EXCEPTION 'admission detail response did not minimize applicant photo URL: %', result;
  END IF;

  result := public.rpc_get_students('valid-teacher-a');
  IF result->>'ok' IS DISTINCT FROM 'true'
     OR jsonb_array_length(result->'rows') <> 1
     OR result->'rows'->0->>'student_id' IS DISTINCT FROM 'student-a' THEN
    RAISE EXCEPTION 'teacher roster crossed its assigned class boundary: %', result;
  END IF;

  result := public.rpc_get_student_by_id('valid-teacher-a', 'student-b');
  IF result->>'error' IS DISTINCT FROM 'permission_denied' THEN
    RAISE EXCEPTION 'teacher could read a student outside assigned class: %', result;
  END IF;

  result := public.rpc_set_student_photo('valid-teacher-a', 'student-b', 'school-a/students/student-b/unauthorized.jpg');
  IF result->>'error' IS DISTINCT FROM 'permission_denied' THEN
    RAISE EXCEPTION 'teacher could change photo outside assigned class: %', result;
  END IF;

  result := public.rpc_set_student_photo('valid-teacher-a', 'student-a', 'school-a/students/student-a/new-photo.jpg');
  student_payload := result->'student';
  IF result->>'ok' IS DISTINCT FROM 'true'
     OR student_payload->>'photo_source_available' IS DISTINCT FROM 'true'
     OR student_payload ? 'photo_url' THEN
    RAISE EXCEPTION 'authorized photo update did not return minimized response: %', result;
  END IF;

  result := public.rpc_parent_google_login('qr-token-a', 'parent-a@example.test', 'runtime-test');
  student_payload := result->'student';
  IF result->>'ok' IS DISTINCT FROM 'true'
     OR student_payload->>'photo_source_available' IS DISTINCT FROM 'true'
     OR student_payload ? 'photo_url' THEN
    RAISE EXCEPTION 'parent login response did not minimize student photo URL: %', result;
  END IF;
END
$success_contract$;

SELECT 'PASS: Photo Privacy migration applies; 13 RPCs retain restricted grants, SECURITY DEFINER, search_path, and fail-closed session behavior' AS result;
