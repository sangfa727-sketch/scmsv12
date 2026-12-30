-- Runtime authorization regression for class_subject permission revocation.
-- Mirrors the canonical helper from 20260929071000_teacher_permission_engine.sql
-- plus the must_change_password gate added by 20261116131916_enforce_first_login_password_gate.sql.
-- Disposable PostgreSQL fixture only; never targets Production.

CREATE TABLE public.teachers (
  teacher_id text PRIMARY KEY, school_id text NOT NULL, role text NOT NULL,
  status text NOT NULL, must_change_password boolean NOT NULL DEFAULT false
);
CREATE TABLE public.app_web_sessions (
  session_token text PRIMARY KEY, teacher_id text NOT NULL, school_id text NOT NULL,
  role text NOT NULL, expires_at timestamptz NOT NULL
);
CREATE TABLE public.permission_definitions (
  permission_key text PRIMARY KEY, scope_type text NOT NULL, is_active boolean NOT NULL DEFAULT true
);
CREATE TABLE public.role_permissions (
  role text NOT NULL, permission_key text NOT NULL, allowed boolean NOT NULL,
  PRIMARY KEY(role, permission_key)
);
CREATE TABLE public.teacher_permissions (
  id bigserial PRIMARY KEY, school_id text NOT NULL, teacher_id text NOT NULL,
  permission_key text NOT NULL, scope_type text NOT NULL, class_name text,
  subject_id bigint, allowed boolean NOT NULL, updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE public.teacher_class_assignments (
  school_id text NOT NULL, teacher_id text NOT NULL, class_name text NOT NULL, is_active boolean NOT NULL
);
CREATE TABLE public.teacher_subject_assignments (
  school_id text NOT NULL, teacher_id text NOT NULL, subject_id bigint NOT NULL,
  class_name text NOT NULL, is_active boolean NOT NULL
);

CREATE SCHEMA IF NOT EXISTS private;
CREATE OR REPLACE FUNCTION private.web_has_permission(
  p_session_token text, p_permission_key text,
  p_class_name text DEFAULT NULL, p_subject_id bigint DEFAULT NULL
) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_teacher_id text; v_school_id text; v_role text; v_scope text;
  v_role_allowed boolean; v_override boolean; v_assignment boolean;
BEGIN
  IF nullif(trim(p_session_token), '') IS NULL OR nullif(trim(p_permission_key), '') IS NULL THEN
    RETURN false;
  END IF;
  SELECT s.teacher_id,s.school_id,s.role INTO v_teacher_id,v_school_id,v_role
  FROM public.app_web_sessions s
  JOIN public.teachers t ON t.teacher_id=s.teacher_id AND t.school_id=s.school_id AND t.role=s.role
  WHERE s.session_token=p_session_token AND s.expires_at>now()
    AND t.status='active' AND COALESCE(t.must_change_password,false)=false
  LIMIT 1;
  IF v_teacher_id IS NULL THEN RETURN false; END IF;
  SELECT pd.scope_type INTO v_scope FROM public.permission_definitions pd
  WHERE pd.permission_key=p_permission_key AND pd.is_active=true;
  IF v_scope IS NULL THEN RETURN false; END IF;
  SELECT rp.allowed INTO v_role_allowed FROM public.role_permissions rp
  WHERE rp.role=v_role AND rp.permission_key=p_permission_key;
  SELECT tp.allowed INTO v_override FROM public.teacher_permissions tp
  WHERE tp.school_id=v_school_id AND tp.teacher_id=v_teacher_id
    AND tp.permission_key=p_permission_key AND tp.scope_type=v_scope
    AND ((v_scope='global' AND tp.class_name IS NULL AND tp.subject_id IS NULL)
      OR (v_scope='class' AND tp.class_name=nullif(trim(p_class_name),'') AND tp.subject_id IS NULL)
      OR (v_scope='subject' AND tp.subject_id=p_subject_id AND tp.class_name IS NULL)
      OR (v_scope='class_subject' AND tp.class_name=nullif(trim(p_class_name),'') AND tp.subject_id=p_subject_id))
  ORDER BY tp.updated_at DESC,tp.id DESC LIMIT 1;
  IF v_override IS false THEN RETURN false; END IF;
  IF coalesce(v_override,v_role_allowed,false)=false THEN RETURN false; END IF;
  IF v_role IN ('admin','super_admin') THEN RETURN true; END IF;
  IF v_scope='global' THEN RETURN true;
  ELSIF v_scope='class' THEN
    IF nullif(trim(p_class_name),'') IS NULL THEN RETURN false; END IF;
    SELECT EXISTS(SELECT 1 FROM public.teacher_class_assignments a
      WHERE a.school_id=v_school_id AND a.teacher_id=v_teacher_id
      AND a.class_name=trim(p_class_name) AND a.is_active=true) INTO v_assignment;
  ELSIF v_scope='subject' THEN
    IF p_subject_id IS NULL THEN RETURN false; END IF;
    SELECT EXISTS(SELECT 1 FROM public.teacher_subject_assignments a
      WHERE a.school_id=v_school_id AND a.teacher_id=v_teacher_id AND a.subject_id=p_subject_id
      AND a.is_active=true AND (nullif(trim(p_class_name),'') IS NULL OR a.class_name=trim(p_class_name)))
      INTO v_assignment;
  ELSIF v_scope='class_subject' THEN
    IF nullif(trim(p_class_name),'') IS NULL OR p_subject_id IS NULL THEN RETURN false; END IF;
    SELECT EXISTS(
      SELECT 1
      FROM public.teacher_class_assignments ca
      JOIN public.teacher_subject_assignments sa
        ON sa.school_id=ca.school_id
       AND sa.teacher_id=ca.teacher_id
       AND sa.class_name=ca.class_name
       AND sa.subject_id=p_subject_id
       AND sa.is_active=true
      WHERE ca.school_id=v_school_id
        AND ca.teacher_id=v_teacher_id
        AND ca.class_name=trim(p_class_name)
        AND ca.is_active=true
    ) INTO v_assignment;
  ELSE RETURN false;
  END IF;
  RETURN coalesce(v_assignment,false);
END;
$$;

INSERT INTO public.teachers VALUES
 ('T1','S1','teacher','active',false),
 ('T2','S2','teacher','active',false),
 ('A1','S1','admin','active',false),
 ('T3','S1','teacher','active',true),
 ('T4','S1','teacher','inactive',false);
INSERT INTO public.app_web_sessions VALUES
 ('tok-t1','T1','S1','teacher',now()+interval '1 hour'),
 ('tok-t2','T2','S2','teacher',now()+interval '1 hour'),
 ('tok-admin','A1','S1','admin',now()+interval '1 hour'),
 ('tok-first-login','T3','S1','teacher',now()+interval '1 hour'),
 ('tok-inactive','T4','S1','teacher',now()+interval '1 hour'),
 ('tok-expired','T1','S1','teacher',now()-interval '1 hour');
INSERT INTO public.permission_definitions VALUES
 ('homework.view','class_subject',true),('report_card.view','class',true),('students.view','global',true);
INSERT INTO public.role_permissions VALUES
 ('teacher','homework.view',true),('admin','homework.view',true),
 ('teacher','report_card.view',true),('teacher','students.view',true);
INSERT INTO public.teacher_class_assignments VALUES
 ('S1','T1','Grade 1',true),('S1','T1','Grade 2',true),
 ('S1','T2','Grade 1',true),('S2','T1','Grade X',true),('S1','A1','Grade 1',true);
INSERT INTO public.teacher_subject_assignments VALUES
 ('S1','T1',10,'Grade 1',true),('S1','T1',10,'Grade 2',true),
 ('S1','T2',10,'Grade 1',true),('S2','T1',88,'Grade X',true),('S1','A1',10,'Grade 1',true);

DO $$
BEGIN
  IF NOT private.web_has_permission('tok-t1','homework.view','Grade 1',10) THEN
    RAISE EXCEPTION 'active class + subject assignment must allow';
  END IF;
  UPDATE public.teacher_class_assignments SET is_active=false
   WHERE school_id='S1' AND teacher_id='T1' AND class_name='Grade 1';
  IF private.web_has_permission('tok-t1','homework.view','Grade 1',10) THEN
    RAISE EXCEPTION 'revoked class assignment must deny class_subject access';
  END IF;
  IF NOT private.web_has_permission('tok-t1','homework.view','Grade 2',10) THEN
    RAISE EXCEPTION 'revoking one class must preserve another active class';
  END IF;
  UPDATE public.teacher_class_assignments SET is_active=true
   WHERE school_id='S1' AND teacher_id='T1' AND class_name='Grade 1';
  UPDATE public.teacher_subject_assignments SET is_active=false
   WHERE school_id='S1' AND teacher_id='T1' AND class_name='Grade 1';
  IF private.web_has_permission('tok-t1','homework.view','Grade 1',10) THEN
    RAISE EXCEPTION 'revoked subject assignment must deny';
  END IF;
  IF private.web_has_permission('tok-t1','homework.view','Grade 1',11) THEN
    RAISE EXCEPTION 'unassigned subject must deny';
  END IF;
  IF private.web_has_permission('tok-t1','homework.view','Grade X',88) THEN
    RAISE EXCEPTION 'another-school assignments must not cross tenant boundary';
  END IF;
  IF NOT private.web_has_permission('tok-admin','homework.view','Grade 99',999) THEN
    RAISE EXCEPTION 'admin bypass semantics must remain unchanged';
  END IF;
  INSERT INTO public.teacher_permissions(school_id,teacher_id,permission_key,scope_type,class_name,subject_id,allowed)
  VALUES ('S1','A1','homework.view','class_subject','Grade 1',10,false);
  IF private.web_has_permission('tok-admin','homework.view','Grade 1',10) THEN
    RAISE EXCEPTION 'explicit deny must remain authoritative for admin';
  END IF;
  IF NOT private.web_has_permission('tok-t1','report_card.view','Grade 2',NULL) THEN
    RAISE EXCEPTION 'class-scope permission behavior must remain unchanged';
  END IF;
  IF NOT private.web_has_permission('tok-t1','students.view',NULL,NULL) THEN
    RAISE EXCEPTION 'global-scope permission behavior must remain unchanged';
  END IF;
  IF private.web_has_permission('tok-expired','homework.view','Grade 2',10) THEN
    RAISE EXCEPTION 'expired session must deny';
  END IF;
  IF private.web_has_permission('tok-inactive','homework.view','Grade 1',10) THEN
    RAISE EXCEPTION 'inactive teacher must deny';
  END IF;
  IF private.web_has_permission('tok-first-login','homework.view','Grade 1',10) THEN
    RAISE EXCEPTION 'forced password-change session must deny';
  END IF;
END;
$$;

DO $$ BEGIN RAISE NOTICE 'PASS: teacher permission revocation runtime assertions'; END $$;

-- CI PostgreSQL is a plain PostgreSQL service, not a Supabase stack.
-- Create the API roles required by the migration's explicit privilege revocation.
DO $roles$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='anon') THEN CREATE ROLE anon NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='authenticated') THEN CREATE ROLE authenticated NOLOGIN; END IF;
END;
$roles$;

-- Apply the session-revocation trigger migration in this disposable fixture.
\ir ../../supabase/migrations/20261230110000_revoke_sessions_on_teacher_access_change.sql

-- Assignment and permission mutations must revoke every active session for only
-- the affected teacher, while leaving other teachers' sessions untouched.
INSERT INTO public.app_web_sessions VALUES
 ('tok-t1-revoke-class','T1','S1','teacher',now()+interval '1 hour'),
 ('tok-t2-preserve-class','T2','S2','teacher',now()+interval '1 hour');
UPDATE public.teacher_class_assignments
   SET is_active=false
 WHERE school_id='S1' AND teacher_id='T1' AND class_name='Grade 2';
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.app_web_sessions WHERE session_token='tok-t1-revoke-class') THEN
    RAISE EXCEPTION 'class assignment update must revoke target teacher sessions';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.app_web_sessions WHERE session_token='tok-t2-preserve-class') THEN
    RAISE EXCEPTION 'class assignment update must not revoke another teacher sessions';
  END IF;
END;
$$;

INSERT INTO public.app_web_sessions VALUES
 ('tok-t1-revoke-subject','T1','S1','teacher',now()+interval '1 hour');
UPDATE public.teacher_subject_assignments
   SET is_active=false
 WHERE school_id='S1' AND teacher_id='T1' AND class_name='Grade 2';
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.app_web_sessions WHERE session_token='tok-t1-revoke-subject') THEN
    RAISE EXCEPTION 'subject assignment update must revoke target teacher sessions';
  END IF;
END;
$$;

INSERT INTO public.teacher_permissions(school_id,teacher_id,permission_key,scope_type,allowed)
VALUES ('S1','T1','students.view','global',true);
INSERT INTO public.app_web_sessions VALUES
 ('tok-t1-revoke-permission-insert','T1','S1','teacher',now()+interval '1 hour');
UPDATE public.teacher_permissions SET allowed=false
 WHERE school_id='S1' AND teacher_id='T1' AND permission_key='students.view';
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.app_web_sessions WHERE session_token='tok-t1-revoke-permission-insert') THEN
    RAISE EXCEPTION 'permission override update must revoke target teacher sessions';
  END IF;
END;
$$;

INSERT INTO public.app_web_sessions VALUES
 ('tok-t1-revoke-permission-delete','T1','S1','teacher',now()+interval '1 hour');
DELETE FROM public.teacher_permissions
 WHERE school_id='S1' AND teacher_id='T1' AND permission_key='students.view';
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.app_web_sessions WHERE session_token='tok-t1-revoke-permission-delete') THEN
    RAISE EXCEPTION 'permission override delete must revoke target teacher sessions';
  END IF;
END;
$$;

DO $$ BEGIN RAISE NOTICE 'PASS: teacher access mutations revoke target sessions atomically'; END $$;

-- INSERT paths (class_add, subject_add, permission_set) revoke the target teacher too.
INSERT INTO public.app_web_sessions VALUES ('tok-t1-revoke-class-insert','T1','S1','teacher',now()+interval '1 hour');
INSERT INTO public.teacher_class_assignments VALUES ('S1','T1','Grade 3',true);
DO $check$ BEGIN
  IF EXISTS (SELECT 1 FROM public.app_web_sessions WHERE session_token='tok-t1-revoke-class-insert') THEN
    RAISE EXCEPTION 'class assignment insert must revoke target teacher sessions';
  END IF;
END; $check$;

INSERT INTO public.app_web_sessions VALUES ('tok-t1-revoke-subject-insert','T1','S1','teacher',now()+interval '1 hour');
INSERT INTO public.teacher_subject_assignments VALUES ('S1','T1',12,'Grade 3',true);
DO $check$ BEGIN
  IF EXISTS (SELECT 1 FROM public.app_web_sessions WHERE session_token='tok-t1-revoke-subject-insert') THEN
    RAISE EXCEPTION 'subject assignment insert must revoke target teacher sessions';
  END IF;
END; $check$;

INSERT INTO public.app_web_sessions VALUES ('tok-t1-revoke-permission-insert-event','T1','S1','teacher',now()+interval '1 hour');
INSERT INTO public.teacher_permissions(school_id,teacher_id,permission_key,scope_type,allowed)
VALUES ('S1','T1','report_card.view','class','true');
DO $check$ BEGIN
  IF EXISTS (SELECT 1 FROM public.app_web_sessions WHERE session_token='tok-t1-revoke-permission-insert-event') THEN
    RAISE EXCEPTION 'permission override insert must revoke target teacher sessions';
  END IF;
END; $check$;

-- Revocation and the permission change are one transaction: rollback must restore
-- the session as well as the assignment state.
INSERT INTO public.app_web_sessions VALUES
 ('tok-t1-rollback-atomicity','T1','S1','teacher',now()+interval '1 hour');
BEGIN;
UPDATE public.teacher_class_assignments SET is_active=true
 WHERE school_id='S1' AND teacher_id='T1' AND class_name='Grade 2';
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.app_web_sessions WHERE session_token='tok-t1-rollback-atomicity') THEN
    RAISE EXCEPTION 'session must be revoked inside the access mutation transaction';
  END IF;
END;
$$;
ROLLBACK;
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.app_web_sessions WHERE session_token='tok-t1-rollback-atomicity') THEN
    RAISE EXCEPTION 'rollback must restore the session atomically';
  END IF;
END;
$$;
