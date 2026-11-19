\set ON_ERROR_STOP on
CREATE SCHEMA IF NOT EXISTS extensions;
CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA extensions;

CREATE TABLE public.teachers (
  teacher_id text PRIMARY KEY,
  login_name text NOT NULL,
  teacher_name text NOT NULL,
  school_id text NOT NULL,
  status text NOT NULL,
  role text NOT NULL,
  email text,
  photo_url text,
  must_change_password boolean NOT NULL DEFAULT false
);
CREATE TABLE public.app_web_sessions (
  session_token text PRIMARY KEY,
  teacher_id text NOT NULL,
  school_id text NOT NULL,
  role text NOT NULL,
  expires_at timestamptz NOT NULL
);
CREATE TABLE public.teacher_id_cards (
  card_id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  teacher_id text NOT NULL,
  school_id text NOT NULL,
  token_hash text NOT NULL,
  token_prefix text NOT NULL,
  expires_at timestamptz,
  revoked_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  created_by_teacher_id text,
  last_used_at timestamptz
);

\ir ../../supabase/migrations/20261120130000_teacher_id_card_optional_email.sql

INSERT INTO public.teachers
  (teacher_id,login_name,teacher_name,school_id,status,role,email,must_change_password)
VALUES
  ('admin-a','admina','Admin A','school-a','active','admin',NULL,false),
  ('teacher-a','teacher1','Teacher One','school-a','active','teacher',NULL,true),
  ('teacher-b','teacher2','Teacher Two','school-b','active','teacher',NULL,true),
  ('inactive-a','inactive1','Inactive Teacher','school-a','inactive','teacher',NULL,false),
  ('admin-b','adminb','Admin B','school-b','active','admin',NULL,false);

INSERT INTO public.app_web_sessions VALUES
  ('session-a','admin-a','school-a','admin',now()+interval '1 hour'),
  ('session-b','admin-b','school-b','admin',now()+interval '1 hour');

DO $$
DECLARE r jsonb; token_value text;
BEGIN
  r := public.rpc_admin_create_teacher_card('session-a','teacher-a',NULL);
  IF r->>'ok' <> 'true' THEN
    RAISE EXCEPTION 'ID card creation without email failed: %',r;
  END IF;
  token_value := r->>'token';
  IF token_value IS NULL OR length(token_value) <> 48 THEN
    RAISE EXCEPTION 'ID card token missing or invalid length';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.teacher_id_cards
     WHERE teacher_id='teacher-a' AND school_id='school-a'
       AND token_hash=encode(extensions.digest(token_value,'sha256'),'hex')
       AND revoked_at IS NULL
  ) THEN
    RAISE EXCEPTION 'ID card token was not securely persisted';
  END IF;

  r := public.rpc_admin_create_teacher_card('session-b','teacher-a',NULL);
  IF r->>'error' <> 'teacher_not_found' THEN
    RAISE EXCEPTION 'Cross-school card generation was not denied: %',r;
  END IF;

  r := public.rpc_admin_create_teacher_card('session-a','inactive-a',NULL);
  IF r->>'error' <> 'teacher_inactive' THEN
    RAISE EXCEPTION 'Inactive teacher card generation was not denied: %',r;
  END IF;

  r := public.rpc_admin_create_teacher_card('invalid-session','teacher-a',NULL);
  IF r->>'error' <> 'not_admin' THEN
    RAISE EXCEPTION 'Invalid session was not denied: %',r;
  END IF;
END $$;
