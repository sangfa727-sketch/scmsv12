\set ON_ERROR_STOP on
BEGIN;

CREATE SCHEMA IF NOT EXISTS private;
CREATE SCHEMA IF NOT EXISTS extensions;
CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA extensions;

DO $roles$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='anon') THEN
    CREATE ROLE anon NOLOGIN;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='authenticated') THEN
    CREATE ROLE authenticated NOLOGIN;
  END IF;
END
$roles$;

CREATE TABLE public.schools (
  school_id text PRIMARY KEY,
  school_name text NOT NULL,
  status text NOT NULL
);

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
  expires_at timestamptz NOT NULL,
  last_seen_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.ai_confirmation_pending (
  confirmation_id text PRIMARY KEY,
  school_id text NOT NULL,
  consumed_at timestamptz,
  cancelled_at timestamptz
);

CREATE TABLE private.ai_action_execution_registry (
  action text PRIMARY KEY,
  rpc text NOT NULL,
  risk text NOT NULL,
  confirmation_required boolean NOT NULL,
  permission_key text,
  scope_type text,
  classification text,
  active boolean NOT NULL DEFAULT true
);

\ir ../../supabase/migrations/20261101110000_ai_school_active_session_guard.sql

INSERT INTO public.schools(school_id,school_name,status) VALUES
  ('school-a','Synthetic Test School A','active'),
  ('school-b','Synthetic Test School B','active');

INSERT INTO public.teachers(teacher_id,school_id,role,status) VALUES
  ('teacher-a','school-a','admin','active'),
  ('teacher-b','school-b','admin','active');

INSERT INTO private.ai_action_execution_registry
  (action,rpc,risk,confirmation_required,permission_key,scope_type,classification,active)
VALUES
  ('get_students','rpc_get_students','read',false,'students.view','global',null,true),
  ('disabled_action','rpc_disabled_action','read',false,'students.view','global',null,false);

INSERT INTO public.app_web_sessions(session_token,teacher_id,school_id,role,expires_at) VALUES
  ('token-a','teacher-a','school-a','admin',now()+interval '1 day'),
  ('token-b','teacher-b','school-b','admin',now()+interval '1 day');

INSERT INTO public.ai_confirmation_pending(confirmation_id,school_id)
VALUES ('pending-a','school-a'),('pending-b','school-b');

DO $active_registry$
DECLARE
  v_result jsonb;
BEGIN
  v_result := private.rpc_ai_registry_lookup('token-a','get_students');
  IF v_result->>'ok' IS DISTINCT FROM 'true'
     OR v_result->>'active' IS DISTINCT FROM 'true'
     OR v_result->>'scope_type' IS DISTINCT FROM 'global' THEN
    RAISE EXCEPTION 'active registry metadata contract mismatch: %',v_result;
  END IF;

  v_result := private.rpc_ai_registry_lookup('token-a','disabled_action');
  IF v_result->>'error' IS DISTINCT FROM 'action_not_registered' THEN
    RAISE EXCEPTION 'inactive registry action must remain hidden: %',v_result;
  END IF;
END
$active_registry$;

-- Suspending School A must revoke its current session and cancel its pending
-- confirmation, while leaving School B untouched.
UPDATE public.schools SET status='suspended' WHERE school_id='school-a';

DO $school_deactivation$
DECLARE
  v_a_expiry timestamptz;
  v_b_expiry timestamptz;
  v_result jsonb;
  v_insert_rejected boolean := false;
BEGIN
  SELECT expires_at INTO v_a_expiry
    FROM public.app_web_sessions WHERE session_token='token-a';
  SELECT expires_at INTO v_b_expiry
    FROM public.app_web_sessions WHERE session_token='token-b';

  IF v_a_expiry > now() THEN
    RAISE EXCEPTION 'School A session was not revoked: %',v_a_expiry;
  END IF;
  IF v_b_expiry <= now() THEN
    RAISE EXCEPTION 'School B session was incorrectly revoked: %',v_b_expiry;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.ai_confirmation_pending
     WHERE confirmation_id='pending-a' AND cancelled_at IS NOT NULL
  ) THEN
    RAISE EXCEPTION 'School A pending confirmation was not cancelled';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.ai_confirmation_pending
     WHERE confirmation_id='pending-b' AND cancelled_at IS NOT NULL
  ) THEN
    RAISE EXCEPTION 'School B confirmation was incorrectly cancelled';
  END IF;

  v_result := private.rpc_ai_registry_lookup('token-a','get_students');
  IF v_result->>'error' IS DISTINCT FROM 'auth_required' THEN
    RAISE EXCEPTION 'suspended-school session must no longer resolve: %',v_result;
  END IF;

  v_result := private.rpc_ai_registry_lookup('token-b','get_students');
  IF v_result->>'ok' IS DISTINCT FROM 'true'
     OR v_result->>'active' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'School B must remain authorized: %',v_result;
  END IF;

  BEGIN
    INSERT INTO public.app_web_sessions(session_token,teacher_id,school_id,role,expires_at)
    VALUES ('token-a-new','teacher-a','school-a','admin',now()+interval '1 day');
  EXCEPTION WHEN SQLSTATE '28000' THEN
    v_insert_rejected := true;
  END;

  IF NOT v_insert_rejected THEN
    RAISE EXCEPTION 'new session creation for suspended School A was not rejected';
  END IF;

  -- The same session-creation path remains available to an active tenant.
  INSERT INTO public.app_web_sessions(session_token,teacher_id,school_id,role,expires_at)
  VALUES ('token-b-new','teacher-b','school-b','admin',now()+interval '1 day');
END
$school_deactivation$;

-- An inactive school cannot have a session silently renewed by a caller.
DO $renewal_guard$
DECLARE
  v_rejected boolean := false;
BEGIN
  BEGIN
    UPDATE public.app_web_sessions
       SET expires_at=now()+interval '30 days'
     WHERE session_token='token-a';
  EXCEPTION WHEN SQLSTATE '28000' THEN
    v_rejected := true;
  END;

  IF NOT v_rejected THEN
    RAISE EXCEPTION 'suspended-school session renewal was not rejected';
  END IF;
END
$renewal_guard$;

-- Re-activation does not resurrect previously revoked sessions.
UPDATE public.schools SET status='active' WHERE school_id='school-a';

DO $no_resurrection$
BEGIN
  IF (SELECT expires_at FROM public.app_web_sessions WHERE session_token='token-a') > now() THEN
    RAISE EXCEPTION 're-activating a school must not resurrect old sessions';
  END IF;
END
$no_resurrection$;

SELECT 'PASS: active-school session issuance, revocation, renewal guard, confirmation cancellation, and registry active metadata' AS result;

ROLLBACK;
