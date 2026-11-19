\set ON_ERROR_STOP on
CREATE TABLE public.app_web_sessions (
  session_token text PRIMARY KEY, teacher_id text NOT NULL, school_id text NOT NULL,
  role text NOT NULL, expires_at timestamptz NOT NULL
);
CREATE TABLE public.teachers (
  teacher_id text PRIMARY KEY, login_name text NOT NULL, teacher_name text NOT NULL,
  school_id text NOT NULL, status text NOT NULL, role text NOT NULL, email text,
  password_hash text, must_change_password boolean NOT NULL DEFAULT false,
  password_changed_at timestamptz
);
CREATE UNIQUE INDEX teachers_login_name_lower_uq ON public.teachers (lower(login_name));
CREATE UNIQUE INDEX teachers_email_ci_unique_idx ON public.teachers (lower(trim(email)))
  WHERE nullif(trim(email), '') IS NOT NULL;
CREATE TABLE public.schools (school_id text PRIMARY KEY);
CREATE OR REPLACE FUNCTION public._scms_hash_password(p_password text)
RETURNS text LANGUAGE sql IMMUTABLE SET search_path TO 'public', 'pg_temp'
AS $$ SELECT 'test-hash:' || p_password $$;

\ir ../../supabase/migrations/20261120110000_teacher_create_optional_email_and_role_alignment.sql

INSERT INTO public.schools VALUES ('school-A'), ('school-B');
INSERT INTO public.teachers
  (teacher_id,login_name,teacher_name,school_id,status,role,password_hash,must_change_password)
VALUES
  ('admin-A','admina','Admin A','school-A','active','admin','hash-a',false),
  ('admin-B','adminb','Admin B','school-B','active','admin','hash-b',false);
INSERT INTO public.app_web_sessions VALUES
  ('session-A','admin-A','school-A','admin',now()+interval '1 hour'),
  ('session-B','admin-B','school-B','admin',now()+interval '1 hour'),
  ('expired-A','admin-A','school-A','admin',now()-interval '1 hour');

DO $$
DECLARE r jsonb;
BEGIN
  r := public.rpc_admin_create_teacher_v2('session-A','teacher-1','teacher1','Teacher One','secret1','teacher',NULL);
  IF r->>'ok' <> 'true' THEN RAISE EXCEPTION 'optional email create failed: %',r; END IF;
  IF (SELECT email IS NOT NULL OR school_id <> 'school-A' OR password_hash <> 'test-hash:secret1' OR must_change_password IS NOT TRUE FROM teachers WHERE teacher_id='teacher-1') THEN
    RAISE EXCEPTION 'optional-email teacher row integrity failed';
  END IF;
  r := public.rpc_admin_create_teacher_v2('session-A','TEACHER-1','teacherx','Teacher Duplicate ID','secret2','teacher',NULL);
  IF r->>'error' <> 'duplicate_id' THEN RAISE EXCEPTION 'case-insensitive teacher ID guard failed: %',r; END IF;
  r := public.rpc_admin_create_teacher_v2('session-A','teacher-2','TEACHER1','Teacher Two','secret2','teacher',NULL);
  IF r->>'error' <> 'duplicate_login_name' THEN RAISE EXCEPTION 'duplicate login guard failed: %',r; END IF;
  r := public.rpc_admin_create_teacher_v2('session-A','teacher-3','teacher3','Teacher Three','secret3','teacher','bad-email');
  IF r->>'error' <> 'invalid_email' THEN RAISE EXCEPTION 'invalid email guard failed: %',r; END IF;
  r := public.rpc_admin_create_teacher_v2('expired-A','teacher-4','teacher4','Teacher Four','secret4','teacher',NULL);
  IF r->>'error' <> 'not_admin' THEN RAISE EXCEPTION 'expired session guard failed: %',r; END IF;
  r := public.rpc_admin_create_teacher_v2('session-A','teacher-5','teacher5','Teacher Five','secret5','admin',NULL);
  IF r->>'error' <> 'insufficient_role' THEN RAISE EXCEPTION 'admin escalation guard failed: %',r; END IF;
  r := public.rpc_admin_create_teacher_v2('session-B','teacher-6','teacher6','Teacher Six','secret6','teacher',NULL);
  IF r->>'school_id' <> 'school-B' THEN RAISE EXCEPTION 'tenant binding failed: %',r; END IF;
  r := public.rpc_admin_create_teacher_v2('session-A','teacher-7','teacher7','Teacher Seven','secret7','assistant_teacher',NULL);
  IF r->>'ok' <> 'true' THEN RAISE EXCEPTION 'supported role creation failed: %',r; END IF;
  r := public.rpc_admin_create_teacher_v2('session-A','teacher-8','teacher8','Teacher Eight','secret8','teacher','teacher@example.org');
  IF r->>'ok' <> 'true' THEN RAISE EXCEPTION 'email supplied create failed: %',r; END IF;
  r := public.rpc_admin_create_teacher_v2('session-A','teacher-9','teacher9','Teacher Nine','secret9','teacher','TEACHER@example.org');
  IF r->>'error' <> 'duplicate_email' THEN RAISE EXCEPTION 'duplicate email guard failed: %',r; END IF;
END $$;
