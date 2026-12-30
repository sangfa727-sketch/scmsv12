\set ON_ERROR_STOP on

-- Disposable PostgreSQL runtime harness for the Health authorization migration.
-- Never connects to live Supabase or uses production records.
DO $roles$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'postgres') THEN CREATE ROLE postgres NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN CREATE ROLE anon NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN CREATE ROLE authenticated NOLOGIN; END IF;
END;
$roles$;

CREATE SCHEMA IF NOT EXISTS private;
CREATE TABLE public.schools (school_id text PRIMARY KEY, status text NOT NULL DEFAULT 'active');
CREATE TABLE public.teachers (
  teacher_id text PRIMARY KEY, school_id text NOT NULL, role text NOT NULL, status text NOT NULL DEFAULT 'active'
);
CREATE TABLE public.app_web_sessions (
  session_token text PRIMARY KEY, teacher_id text NOT NULL, school_id text NOT NULL,
  role text NOT NULL, expires_at timestamptz NOT NULL
);
CREATE TABLE public.students (
  student_id text PRIMARY KEY, school_id text NOT NULL, class text, name_en text, status text DEFAULT 'active'
);
CREATE TABLE public.permission_definitions (
  permission_key text PRIMARY KEY, category text NOT NULL, description text NOT NULL,
  scope_type text NOT NULL, is_sensitive boolean NOT NULL DEFAULT false, is_active boolean NOT NULL DEFAULT true
);
CREATE TABLE public.role_permissions (
  role text NOT NULL, permission_key text NOT NULL, allowed boolean NOT NULL,
  PRIMARY KEY (role, permission_key)
);
CREATE TABLE public.teacher_permissions (
  id bigserial PRIMARY KEY, school_id text NOT NULL, teacher_id text NOT NULL,
  permission_key text NOT NULL, scope_type text NOT NULL, class_name text,
  subject_id bigint, allowed boolean NOT NULL, updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE public.teacher_class_assignments (
  school_id text NOT NULL, teacher_id text NOT NULL, class_name text NOT NULL, is_active boolean NOT NULL DEFAULT true
);
CREATE TABLE public.student_health_profiles (
  student_id text PRIMARY KEY, school_id text NOT NULL, blood_type text, allergies text,
  medical_conditions text, medications text, emergency_contact_name text, emergency_contact_phone text,
  emergency_contact_relation text, doctor_name text, doctor_phone text, notes text, updated_by text
);
CREATE TABLE public.immunizations (
  id bigserial PRIMARY KEY, student_id text NOT NULL, school_id text NOT NULL,
  vaccine_name text NOT NULL, dose_number integer, date_given date, notes text, created_by text
);
CREATE TABLE public.health_visits (
  id bigserial PRIMARY KEY, student_id text NOT NULL, school_id text NOT NULL,
  name_en text, class text, date date NOT NULL, reason text NOT NULL, treatment text, notes text, teacher_id text
);

INSERT INTO public.schools VALUES ('school-a','active'),('school-b','active');
INSERT INTO public.teachers VALUES
 ('admin-a','school-a','admin','active'),
 ('teacher-a','school-a','teacher','active'),
 ('teacher-b','school-b','teacher','active'),
 ('inactive-a','school-a','teacher','inactive');
INSERT INTO public.app_web_sessions VALUES
 ('session-admin','admin-a','school-a','admin',now()+interval '1 day'),
 ('session-teacher','teacher-a','school-a','teacher',now()+interval '1 day'),
 ('session-expired','teacher-a','school-a','teacher',now()-interval '1 day'),
 ('session-inactive','inactive-a','school-a','teacher',now()+interval '1 day'),
 ('session-school-b','teacher-b','school-b','teacher',now()+interval '1 day');
INSERT INTO public.students(student_id,school_id,class,name_en,status) VALUES
 ('student-a','school-a','Orchid 1','Student A','Active'),
 ('student-b','school-b','Orchid 1','Student B','Active'),
 ('student-no-class','school-a',NULL,'No Class','Active'),
 ('student-inactive','school-a','Orchid 1','Inactive Student','Inactive');
INSERT INTO public.permission_definitions VALUES
 ('students.view','students','View students','class',false,true),
 ('students.edit','students','Edit students','class',false,true);
INSERT INTO public.role_permissions VALUES
 ('admin','students.view',true),('admin','students.edit',true),
 ('teacher','students.view',true),('teacher','students.edit',true);
INSERT INTO public.teacher_class_assignments VALUES ('school-a','teacher-a','Orchid 1',true);

-- Apply the actual PR migration to this disposable database.
\ir ../../supabase/migrations/20261028100000_health_rpc_dedicated_permissions.sql
\ir ../../supabase/migrations/20261231200000_health_archive_read_only.sql

-- Structural assertions from the companion regression test.
\ir ../../supabase/tests/012_health_permission_boundary.sql

DO $health_runtime$
BEGIN
  IF NOT private.web_has_health_student_permission('session-admin','health.view','student-a') THEN
    RAISE EXCEPTION 'active admin with role permission should read same-school student';
  END IF;
  IF NOT private.web_has_health_student_permission('session-admin','health.edit','student-a') THEN
    RAISE EXCEPTION 'active admin with role permission should write same-school student';
  END IF;
  IF NOT private.web_has_health_student_permission('session-teacher','health.view','student-a') THEN
    RAISE EXCEPTION 'assigned teacher with role permission should read class student';
  END IF;
  IF private.web_has_health_student_permission('session-expired','health.view','student-a') THEN
    RAISE EXCEPTION 'expired session must be denied';
  END IF;
  IF private.web_has_health_student_permission('session-inactive','health.view','student-a') THEN
    RAISE EXCEPTION 'inactive teacher must be denied';
  END IF;
  IF NOT private.web_has_health_student_permission('session-admin','health.view','student-inactive') THEN
    RAISE EXCEPTION 'inactive student Health history must remain readable to authorized admin';
  END IF;
  IF private.web_has_health_student_permission('session-admin','health.edit','student-inactive') THEN
    RAISE EXCEPTION 'inactive student Health writes must be blocked even for admin';
  END IF;
  IF private.web_has_health_student_permission('session-teacher','health.edit','student-inactive') THEN
    RAISE EXCEPTION 'inactive student Health writes must be blocked for assigned teacher';
  END IF;

  IF private.web_has_health_student_permission('session-teacher','health.view','student-b') THEN
    RAISE EXCEPTION 'cross-school student ID must be denied';
  END IF;
  IF private.web_has_health_student_permission('session-teacher','health.view','student-no-class') THEN
    RAISE EXCEPTION 'student without a class must be denied';
  END IF;
  IF private.web_has_health_student_permission('session-teacher','health.view','student-a') IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'teacher baseline grant expected before override test';
  END IF;

  INSERT INTO public.teacher_permissions(school_id,teacher_id,permission_key,scope_type,class_name,allowed)
  VALUES ('school-a','teacher-a','health.view','class','Orchid 1',false);
  IF private.web_has_health_student_permission('session-teacher','health.view','student-a') THEN
    RAISE EXCEPTION 'explicit teacher deny must override role grant';
  END IF;

  INSERT INTO public.teacher_permissions(school_id,teacher_id,permission_key,scope_type,class_name,allowed)
  VALUES ('school-a','teacher-a','health.edit','class','Orchid 1',false);
  IF private.web_has_health_student_permission('session-teacher','health.edit','student-a') THEN
    RAISE EXCEPTION 'explicit teacher write deny must be enforced';
  END IF;

  IF has_function_privilege('anon','private.web_has_health_student_permission(text,text,text)','EXECUTE') THEN
    RAISE EXCEPTION 'anon must not execute internal helper';
  END IF;
  IF has_function_privilege('authenticated','private.web_has_health_student_permission(text,text,text)','EXECUTE') THEN
    RAISE EXCEPTION 'authenticated must not execute internal helper';
  END IF;
END;
$health_runtime$;

SELECT 'Health authorization migration runtime tests passed' AS result;
