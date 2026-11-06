-- Minimal isolated schema fixture for rpc_get_ai_chat_context runtime tests.
CREATE EXTENSION IF NOT EXISTS pgcrypto;

DO $roles$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN CREATE ROLE anon NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN CREATE ROLE authenticated NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN CREATE ROLE service_role NOLOGIN; END IF;
END
$roles$;

CREATE TABLE public.schools (
  school_id text PRIMARY KEY,
  school_name text NOT NULL,
  status text NOT NULL
);

CREATE TABLE public.teachers (
  teacher_id text PRIMARY KEY,
  school_id text NOT NULL REFERENCES public.schools(school_id),
  teacher_name text NOT NULL,
  password_hash text NOT NULL,
  status text NOT NULL,
  role text NOT NULL DEFAULT 'teacher',
  must_change_password boolean NOT NULL DEFAULT false
);

CREATE TABLE public.app_web_sessions (
  session_token text PRIMARY KEY,
  teacher_id text NOT NULL,
  school_id text NOT NULL,
  role text NOT NULL DEFAULT 'teacher',
  expires_at timestamptz NOT NULL
);

CREATE TABLE public.chat_messages (
  id bigserial PRIMARY KEY,
  school_id text NOT NULL,
  channel text NOT NULL,
  teacher_id text NOT NULL,
  teacher_name text NOT NULL,
  text text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
