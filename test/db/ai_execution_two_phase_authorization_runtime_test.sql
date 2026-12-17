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
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='service_role') THEN
    CREATE ROLE service_role NOLOGIN;
  END IF;
END
$roles$;

CREATE TABLE public.teachers (
  teacher_id text PRIMARY KEY,
  school_id text NOT NULL,
  role text NOT NULL,
  status text NOT NULL DEFAULT 'active',
  must_change_password boolean NOT NULL DEFAULT false
);

CREATE TABLE public.app_web_sessions (
  session_token text PRIMARY KEY,
  teacher_id text NOT NULL,
  school_id text NOT NULL,
  role text NOT NULL,
  expires_at timestamptz NOT NULL
);

CREATE TABLE public.permission_definitions (
  permission_key text PRIMARY KEY,
  scope_type text NOT NULL,
  is_active boolean NOT NULL DEFAULT true
);

CREATE TABLE private.ai_action_execution_registry (
  action text PRIMARY KEY,
  rpc text NOT NULL UNIQUE,
  risk text NOT NULL,
  confirmation_required boolean NOT NULL,
  permission_key text,
  scope_type text,
  classification text,
  active boolean NOT NULL DEFAULT true
);

CREATE TABLE public.ai_confirmation_pending (
  confirmation_id text PRIMARY KEY,
  session_id text NOT NULL,
  teacher_id text NOT NULL,
  school_id text NOT NULL,
  action_digest text NOT NULL,
  action text NOT NULL,
  resolved_rpc text NOT NULL,
  resolved_args jsonb NOT NULL,
  risk_class text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz NOT NULL,
  consumed_at timestamptz,
  cancelled_at timestamptz
);

CREATE TABLE public.audit_log (
  id bigserial PRIMARY KEY,
  ts timestamptz NOT NULL DEFAULT now(),
  source text NOT NULL,
  actor text NOT NULL,
  action text NOT NULL,
  school_id text NOT NULL,
  payload jsonb NOT NULL,
  correlation_id uuid,
  idempotency_key text
);

CREATE TABLE private.ai_test_permission_grants (
  session_token text NOT NULL,
  permission_key text NOT NULL,
  class_name text,
  subject_id bigint
);

CREATE OR REPLACE FUNCTION private.web_has_permission(
  p_session_token text,
  p_permission_key text,
  p_class_name text,
  p_subject_id bigint
) RETURNS boolean
LANGUAGE sql
STABLE
SET search_path = public, private, pg_temp
AS $function$
  SELECT EXISTS (
    SELECT 1
      FROM private.ai_test_permission_grants g
     WHERE g.session_token=p_session_token
       AND g.permission_key=p_permission_key
       AND g.class_name IS NOT DISTINCT FROM p_class_name
       AND g.subject_id IS NOT DISTINCT FROM p_subject_id
  );
$function$;

\ir ../../supabase/migrations/20261031135501_ai_two_phase_authorization_contract.sql
\ir ../../supabase/migrations/20261004150000_ai_execution_audit_idempotency_contract.sql
\ir ../../supabase/migrations/20261102192509_ai_authorization_proof_persistence.sql

INSERT INTO public.teachers(teacher_id,school_id,role,status) VALUES
  ('teacher-a','school-a','teacher','active'),
  ('teacher-b','school-b','teacher','active');

INSERT INTO public.app_web_sessions(session_token,teacher_id,school_id,role,expires_at) VALUES
  ('token-a','teacher-a','school-a','teacher',now()+interval '1 day'),
  ('token-b','teacher-b','school-b','teacher',now()+interval '1 day');

INSERT INTO public.permission_definitions(permission_key,scope_type,is_active) VALUES
  ('students.edit','class',true),
  ('students.view','global',true),
  ('subjects.edit','subject',true);

INSERT INTO private.ai_action_execution_registry
  (action,rpc,risk,confirmation_required,permission_key,scope_type,classification,active)
VALUES
  ('delete_student','rpc_delete_student','high',true,'students.edit','class',null,true),
  ('get_students','rpc_get_students','read',false,'students.view','global',null,true),
  ('delete_subject','rpc_delete_subject','high',true,'subjects.edit','subject',null,true);

INSERT INTO private.ai_test_permission_grants(session_token,permission_key,class_name,subject_id) VALUES
  ('token-a','students.edit','Grade 5',null),
  ('token-a','students.view',null,null),
  ('token-a','subjects.edit',null,5),
  ('token-b','students.edit','Grade 5',null);

INSERT INTO public.ai_confirmation_pending(
  confirmation_id,session_id,teacher_id,school_id,action_digest,action,
  resolved_rpc,resolved_args,risk_class,created_at,expires_at,consumed_at,cancelled_at
) VALUES
  ('confirm-valid',encode(extensions.digest('token-a','sha256'),'hex'),'teacher-a','school-a',repeat('a',64),
   'delete_student','rpc_delete_student',
   jsonb_build_object('p_student_id',77,'__scms_execution_scope',jsonb_build_object('class_name','Grade 5','subject_id',null)),
   'high',now(),now()+interval '4 minutes',now(),null),
  ('confirm-cross-school',encode(extensions.digest('token-b','sha256'),'hex'),'teacher-b','school-b',repeat('b',64),
   'delete_student','rpc_delete_student',
   jsonb_build_object('p_student_id',78,'__scms_execution_scope',jsonb_build_object('class_name','Grade 5','subject_id',null)),
   'high',now(),now()+interval '4 minutes',now(),null),
  ('confirm-pending',encode(extensions.digest('token-a','sha256'),'hex'),'teacher-a','school-a',repeat('c',64),
   'delete_student','rpc_delete_student',
   jsonb_build_object('p_student_id',79,'__scms_execution_scope',jsonb_build_object('class_name','Grade 5','subject_id',null)),
   'high',now(),now()+interval '4 minutes',null,null),
  ('confirm-cancelled',encode(extensions.digest('token-a','sha256'),'hex'),'teacher-a','school-a',repeat('d',64),
   'delete_student','rpc_delete_student',
   jsonb_build_object('p_student_id',80,'__scms_execution_scope',jsonb_build_object('class_name','Grade 5','subject_id',null)),
   'high',now(),now()+interval '4 minutes',null,now()),
  ('confirm-expired',encode(extensions.digest('token-a','sha256'),'hex'),'teacher-a','school-a',repeat('e',64),
   'delete_student','rpc_delete_student',
   jsonb_build_object('p_student_id',81,'__scms_execution_scope',jsonb_build_object('class_name','Grade 5','subject_id',null)),
   'high',now()-interval '2 minutes',now()-interval '1 second',now()-interval '2 minutes',null),
  ('confirm-action-mismatch',encode(extensions.digest('token-a','sha256'),'hex'),'teacher-a','school-a',repeat('f',64),
   'update_student','rpc_update_student',
   jsonb_build_object('p_student_id',82,'__scms_execution_scope',jsonb_build_object('class_name','Grade 5','subject_id',null)),
   'high',now(),now()+interval '4 minutes',now(),null),
  ('confirm-risk-mismatch',encode(extensions.digest('token-a','sha256'),'hex'),'teacher-a','school-a',repeat('1',64),
   'delete_student','rpc_delete_student',
   jsonb_build_object('p_student_id',83,'__scms_execution_scope',jsonb_build_object('class_name','Grade 5','subject_id',null)),
   'medium',now(),now()+interval '4 minutes',now(),null),
  ('confirm-scope-mismatch',encode(extensions.digest('token-a','sha256'),'hex'),'teacher-a','school-a',repeat('2',64),
   'delete_student','rpc_delete_student',
   jsonb_build_object('p_student_id',84,'__scms_execution_scope',jsonb_build_object('class_name','Grade 6','subject_id',null)),
   'high',now(),now()+interval '4 minutes',now(),null),
  ('confirm-permission-revoked',encode(extensions.digest('token-a','sha256'),'hex'),'teacher-a','school-a',repeat('3',64),
   'delete_student','rpc_delete_student',
   jsonb_build_object('p_student_id',85,'__scms_execution_scope',jsonb_build_object('class_name','Grade 5','subject_id',null)),
   'high',now(),now()+interval '4 minutes',now(),null),
  ('confirm-digest-check',encode(extensions.digest('token-a','sha256'),'hex'),'teacher-a','school-a',repeat('4',64),
   'delete_student','rpc_delete_student',
   jsonb_build_object('p_student_id',86,'__scms_execution_scope',jsonb_build_object('class_name','Grade 5','subject_id',null)),
   'high',now(),now()+interval '4 minutes',now(),null),
  ('confirm-malformed-scope',encode(extensions.digest('token-a','sha256'),'hex'),'teacher-a','school-a',repeat('5',64),
   'delete_student','rpc_delete_student',
   jsonb_build_object('p_student_id',87,'__scms_execution_scope',jsonb_build_object('class_name',5,'subject_id',null)),
   'high',now(),now()+interval '4 minutes',now(),null);

CREATE OR REPLACE FUNCTION private.ai_test_execution_key(p_session_token text,p_confirmation_id text,p_action_digest text)
RETURNS text
LANGUAGE sql
IMMUTABLE
AS $function$
  SELECT 'ai_confirm_' || encode(
    extensions.digest(
      encode(extensions.digest(p_session_token,'sha256'),'hex') || ':' ||
      trim(p_confirmation_id) || ':' || lower(trim(p_action_digest)),
      'sha256'
    ),
    'hex'
  );
$function$;

CREATE OR REPLACE FUNCTION private.assert_ai_auth_error(p_result jsonb,p_expected text)
RETURNS void LANGUAGE plpgsql AS $function$
BEGIN
  IF p_result->>'error' IS DISTINCT FROM p_expected THEN
    RAISE EXCEPTION 'Expected error %, received %',p_expected,p_result;
  END IF;
END;
$function$;

DO $preflight$
DECLARE
  v_result jsonb;
BEGIN
  DELETE FROM private.ai_test_permission_grants
   WHERE session_token='token-a' AND permission_key='students.edit';

  v_result := public.rpc_ai_execution_authorize(
    'token-a','delete_student','rpc_delete_student','students.edit','Grade 5',null,false
  );
  PERFORM private.assert_ai_auth_error(v_result,'permission_denied');

  INSERT INTO private.ai_test_permission_grants(session_token,permission_key,class_name,subject_id)
  VALUES('token-a','students.edit','Grade 5',null);

  v_result := public.rpc_ai_execution_authorize(
    'token-a','delete_student','rpc_delete_student','students.edit','Grade 5',null,false
  );
  IF v_result->>'ok' IS DISTINCT FROM 'true'
     OR v_result->>'authorized' IS DISTINCT FROM 'true'
     OR v_result->>'confirmation_required' IS DISTINCT FROM 'true'
     OR v_result->>'execution_ready' IS DISTINCT FROM 'false'
     OR v_result->>'permission_key' IS DISTINCT FROM 'students.edit'
     OR v_result->>'scope_type' IS DISTINCT FROM 'class' THEN
    RAISE EXCEPTION 'Preflight contract mismatch: %',v_result;
  END IF;

  v_result := public.rpc_ai_execution_authorize(
    'token-a','delete_student','rpc_delete_student','students.edit','Grade 5',null,true
  );
  PERFORM private.assert_ai_auth_error(v_result,'confirmation_proof_required');

  v_result := public.rpc_ai_execution_authorize(
    'token-a','delete_subject','rpc_delete_subject','subjects.edit','Grade 5',5,false
  );
  PERFORM private.assert_ai_auth_error(v_result,'scope_input_invalid');

  v_result := public.rpc_ai_execution_authorize(
    'token-a','delete_subject','rpc_delete_subject','subjects.edit',null,5,false
  );
  IF v_result->>'ok' IS DISTINCT FROM 'true'
     OR v_result->>'execution_ready' IS DISTINCT FROM 'false'
     OR v_result->>'scope_type' IS DISTINCT FROM 'subject' THEN
    RAISE EXCEPTION 'Subject-only preflight scope mismatch: %',v_result;
  END IF;

  v_result := public.rpc_ai_execution_authorize(
    'token-a','get_students','rpc_get_students','students.view',null,null,false
  );
  IF v_result->>'ok' IS DISTINCT FROM 'true'
     OR v_result->>'execution_ready' IS DISTINCT FROM 'true'
     OR v_result->>'confirmation_required' IS DISTINCT FROM 'false' THEN
    RAISE EXCEPTION 'Non-confirmation action should be execution-ready: %',v_result;
  END IF;
END
$preflight$;

DO $execution$
DECLARE
  v_result jsonb;
  v_digest text := repeat('a',64);
BEGIN
  v_result := public.rpc_ai_execution_authorize(
    'token-a','delete_subject','rpc_delete_subject','subjects.edit',
    'Grade 5',5,true,'missing-id',v_digest,private.ai_test_execution_key('token-a','missing-id',v_digest)
  );
  PERFORM private.assert_ai_auth_error(v_result,'scope_input_invalid');

  v_result := public.rpc_ai_execution_authorize(
    'token-a','delete_student','rpc_delete_student','students.edit',
    'Grade 5',null,true,'confirm-valid',v_digest,private.ai_test_execution_key('token-a','confirm-valid',v_digest)
  );
  IF v_result->>'ok' IS DISTINCT FROM 'true'
     OR v_result->>'authorized' IS DISTINCT FROM 'true'
     OR v_result->>'execution_ready' IS DISTINCT FROM 'true'
     OR v_result->>'confirmation_consumed' IS DISTINCT FROM 'true'
     OR v_result->>'confirmation_id' IS DISTINCT FROM 'confirm-valid'
     OR v_result->>'action_digest' IS DISTINCT FROM v_digest
     OR v_result->>'execution_authorized_at' IS NULL THEN
    RAISE EXCEPTION 'Execution authorization contract mismatch: %',v_result;
  END IF;

  v_result := public.rpc_ai_execution_authorize(
    'token-a','delete_student','rpc_delete_student','students.edit',
    'Grade 5',null,true,'confirm-valid',v_digest,private.ai_test_execution_key('token-a','confirm-valid',v_digest)
  );
  IF v_result->>'ok' IS DISTINCT FROM 'true'
     OR v_result->>'execution_authorization_replayed' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'same execution attempt must be safely replayable: %',v_result;
  END IF;

  UPDATE public.ai_confirmation_pending
     SET expires_at=now()-interval '1 second'
   WHERE confirmation_id='confirm-valid';

  v_result := public.rpc_ai_execution_authorize(
    'token-a','delete_student','rpc_delete_student','students.edit',
    'Grade 5',null,true,'confirm-valid',v_digest,private.ai_test_execution_key('token-a','confirm-valid',v_digest)
  );
  IF v_result->>'ok' IS DISTINCT FROM 'true'
     OR v_result->>'execution_authorization_replayed' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'same-key authorization replay must survive confirmation expiry: %',v_result;
  END IF;

  DELETE FROM private.ai_test_permission_grants
   WHERE session_token='token-a' AND permission_key='students.edit';
  v_result := public.rpc_ai_execution_authorize(
    'token-a','delete_student','rpc_delete_student','students.edit',
    'Grade 5',null,true,'confirm-valid',v_digest,private.ai_test_execution_key('token-a','confirm-valid',v_digest)
  );
  PERFORM private.assert_ai_auth_error(v_result,'permission_denied');
  INSERT INTO private.ai_test_permission_grants(session_token,permission_key,class_name,subject_id)
  VALUES('token-a','students.edit','Grade 5',null);

  v_result := public.rpc_ai_execution_authorize(
    'token-a','delete_student','rpc_delete_student','students.edit',
    'Grade 5',null,true,'confirm-valid',v_digest,'different-execution-key'
  );
  PERFORM private.assert_ai_auth_error(v_result,'execution_idempotency_binding_mismatch');

  v_result := public.rpc_ai_execution_authorize(
    'token-a','delete_student','rpc_delete_student','students.edit',
    'Grade 5',null,false,'confirm-valid',v_digest,private.ai_test_execution_key('token-a','confirm-valid',v_digest)
  );
  PERFORM private.assert_ai_auth_error(v_result,'confirmation_execution_proof_missing');

  v_result := public.rpc_ai_execution_authorize(
    'token-a','delete_student','rpc_delete_student','students.edit',
    'Grade 5',null,true,'missing-id',v_digest,private.ai_test_execution_key('token-a','missing-id',v_digest)
  );
  PERFORM private.assert_ai_auth_error(v_result,'confirmation_not_found');

  v_result := public.rpc_ai_execution_authorize(
    'token-a','delete_student','rpc_delete_student','students.edit',
    'Grade 5',null,true,'confirm-expired',repeat('e',64),private.ai_test_execution_key('token-a','confirm-expired',repeat('e',64))
  );
  PERFORM private.assert_ai_auth_error(v_result,'confirmation_expired');

  v_result := public.rpc_ai_execution_authorize(
    'token-a','delete_student','rpc_delete_student','students.edit',
    'Grade 5',null,true,'confirm-digest-check',repeat('5',64),private.ai_test_execution_key('token-a','confirm-digest-check',repeat('5',64))
  );
  PERFORM private.assert_ai_auth_error(v_result,'confirmation_digest_mismatch');

  v_result := public.rpc_ai_execution_authorize(
    'token-a','delete_student','rpc_delete_student','students.edit',
    'Grade 5',null,true,'confirm-valid','',private.ai_test_execution_key('token-a','confirm-valid','')
  );
  PERFORM private.assert_ai_auth_error(v_result,'confirmation_execution_proof_missing');

  v_result := public.rpc_ai_execution_authorize(
    'token-a','delete_student','rpc_delete_student','students.edit',
    'Grade 5',null,true,'confirm-cross-school',repeat('b',64),private.ai_test_execution_key('token-a','confirm-cross-school',repeat('b',64))
  );
  PERFORM private.assert_ai_auth_error(v_result,'confirmation_scope_mismatch');

  v_result := public.rpc_ai_execution_authorize(
    'token-a','delete_student','rpc_delete_student','students.edit',
    'Grade 5',null,true,'confirm-pending',repeat('c',64),private.ai_test_execution_key('token-a','confirm-pending',repeat('c',64))
  );
  PERFORM private.assert_ai_auth_error(v_result,'confirmation_not_consumed');

  v_result := public.rpc_ai_execution_authorize(
    'token-a','delete_student','rpc_delete_student','students.edit',
    'Grade 5',null,true,'confirm-cancelled',repeat('d',64),private.ai_test_execution_key('token-a','confirm-cancelled',repeat('d',64))
  );
  PERFORM private.assert_ai_auth_error(v_result,'confirmation_cancelled');

  v_result := public.rpc_ai_execution_authorize(
    'token-a','delete_student','rpc_delete_student','students.edit',
    'Grade 5',null,true,'confirm-expired',repeat('e',64),private.ai_test_execution_key('token-a','confirm-expired',repeat('e',64))
  );
  PERFORM private.assert_ai_auth_error(v_result,'confirmation_expired');

  v_result := public.rpc_ai_execution_authorize(
    'token-a','delete_student','rpc_delete_student','students.edit',
    'Grade 5',null,true,'confirm-action-mismatch',repeat('f',64),private.ai_test_execution_key('token-a','confirm-action-mismatch',repeat('f',64))
  );
  PERFORM private.assert_ai_auth_error(v_result,'confirmation_action_mismatch');

  v_result := public.rpc_ai_execution_authorize(
    'token-a','delete_student','rpc_delete_student','students.edit',
    'Grade 5',null,true,'confirm-risk-mismatch',repeat('1',64),private.ai_test_execution_key('token-a','confirm-risk-mismatch',repeat('1',64))
  );
  PERFORM private.assert_ai_auth_error(v_result,'confirmation_risk_changed');

  v_result := public.rpc_ai_execution_authorize(
    'token-a','delete_student','rpc_delete_student','students.edit',
    'Grade 5',null,true,'confirm-scope-mismatch',repeat('2',64),private.ai_test_execution_key('token-a','confirm-scope-mismatch',repeat('2',64))
  );
  PERFORM private.assert_ai_auth_error(v_result,'confirmation_scope_mismatch');

  DELETE FROM private.ai_test_permission_grants
   WHERE session_token='token-a' AND permission_key='students.edit';

  v_result := public.rpc_ai_execution_authorize(
    'token-a','delete_student','rpc_delete_student','students.edit',
    'Grade 5',null,true,'confirm-malformed-scope',repeat('5',64),private.ai_test_execution_key('token-a','confirm-malformed-scope',repeat('5',64))
  );
  PERFORM private.assert_ai_auth_error(v_result,'confirmation_scope_invalid');

  v_result := public.rpc_ai_execution_authorize(
    'token-a','delete_student','rpc_delete_student','students.edit',
    'Grade 5',null,true,'confirm-permission-revoked',repeat('3',64),private.ai_test_execution_key('token-a','confirm-permission-revoked',repeat('3',64))
  );
  PERFORM private.assert_ai_auth_error(v_result,'permission_denied');

  v_result := public.rpc_ai_execution_authorize(
    'token-a','delete_student','rpc_delete_student','students.edit',
    'Grade 5',null,true,'confirm-valid','not-a-digest',private.ai_test_execution_key('token-a','confirm-valid','not-a-digest')
  );
  PERFORM private.assert_ai_auth_error(v_result,'confirmation_execution_proof_missing');
END
$execution$;

DO $overload$
DECLARE
  v_count integer;
  v_defaults integer;
BEGIN
  SELECT count(*) INTO v_count
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
   WHERE n.nspname='public'
     AND p.proname='rpc_ai_execution_authorize'
     AND p.pronargs IN (7,10);
  IF v_count <> 2 THEN
    RAISE EXCEPTION 'Expected exactly two authorization overloads (7 and 10 args), found %',v_count;
  END IF;

  SELECT pronargdefaults INTO v_defaults
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
   WHERE n.nspname='public'
     AND p.proname='rpc_ai_execution_authorize'
     AND p.pronargs=10;
  IF v_defaults <> 0 THEN
    RAISE EXCEPTION 'Execution overload must not have default arguments; found %',v_defaults;
  END IF;
END
$overload$;

-- Commit fixtures so independent PostgreSQL sessions can contend on the same row.
COMMIT;

-- Restore the grant removed by the permission-revocation negative case.
INSERT INTO private.ai_test_permission_grants(session_token,permission_key,class_name,subject_id)
VALUES('token-a','students.edit','Grade 5',null);

CREATE EXTENSION IF NOT EXISTS dblink;

INSERT INTO public.ai_confirmation_pending(
  confirmation_id,session_id,teacher_id,school_id,action_digest,action,
  resolved_rpc,resolved_args,risk_class,created_at,expires_at,consumed_at,cancelled_at
) VALUES (
  'confirm-concurrent',encode(extensions.digest('token-a','sha256'),'hex'),'teacher-a','school-a',repeat('6',64),
  'delete_student','rpc_delete_student',
  jsonb_build_object('p_student_id',88,'__scms_execution_scope',jsonb_build_object('class_name','Grade 5','subject_id',null)),
  'high',now(),now()+interval '4 minutes',now(),null
);

CREATE OR REPLACE FUNCTION private.ai_test_authorize_and_pause()
RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE
  v_digest text := repeat('6',64);
  v_result jsonb;
BEGIN
  v_result := public.rpc_ai_execution_authorize(
    'token-a','delete_student','rpc_delete_student','students.edit',
    'Grade 5',null,true,'confirm-concurrent',v_digest,
    private.ai_test_execution_key('token-a','confirm-concurrent',v_digest)
  );
  -- Hold the transaction-level row lock long enough for the second session to contend.
  PERFORM pg_sleep(3);
  RETURN v_result;
END;
$function$;

CREATE TEMP TABLE ai_concurrent_results (
  caller text PRIMARY KEY,
  result jsonb NOT NULL
);

SELECT dblink_connect('auth_first','host=127.0.0.1 port=5432 dbname=' || current_database() || ' user=scms_ai_auth_test password=scms_ai_auth_test');
SELECT dblink_connect('auth_second','host=127.0.0.1 port=5432 dbname=' || current_database() || ' user=scms_ai_auth_test password=scms_ai_auth_test');

SELECT dblink_send_query(
  'auth_first',
  'SELECT private.ai_test_authorize_and_pause() AS result'
);
SELECT pg_sleep(0.5);
SELECT dblink_send_query(
  'auth_second',
  $query$
    SELECT public.rpc_ai_execution_authorize(
      'token-a','delete_student','rpc_delete_student','students.edit',
      'Grade 5',null,true,'confirm-concurrent',repeat('6',64),
      private.ai_test_execution_key('token-a','confirm-concurrent',repeat('6',64))
    ) AS result
  $query$
);

INSERT INTO ai_concurrent_results(caller,result)
SELECT 'first',result
  FROM dblink_get_result('auth_first') AS t(result jsonb);

INSERT INTO ai_concurrent_results(caller,result)
SELECT 'second',result
  FROM dblink_get_result('auth_second') AS t(result jsonb);

DO $concurrency$
DECLARE
  v_first jsonb;
  v_second jsonb;
BEGIN
  SELECT result INTO v_first FROM ai_concurrent_results WHERE caller='first';
  SELECT result INTO v_second FROM ai_concurrent_results WHERE caller='second';

  IF v_first->>'ok' IS DISTINCT FROM 'true'
     OR v_first->>'execution_authorization_replayed' = 'true' THEN
    RAISE EXCEPTION 'First concurrent authorization must claim the confirmation exactly once: %',v_first;
  END IF;

  IF v_second->>'ok' IS DISTINCT FROM 'true'
     OR v_second->>'execution_authorization_replayed' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'Second same-key concurrent authorization must return a replay: %',v_second;
  END IF;
END
$concurrency$;

SELECT dblink_disconnect('auth_first');
SELECT dblink_disconnect('auth_second');

-- Non-confirmation actions mint a proof only through the new 8-argument overload.
DO $proof_nonconfirmation$
DECLARE
  v_result jsonb;
  v_digest text := repeat('9',64);
  v_key text := 'ai-noconfirm-success-001';
  v_correlation uuid := gen_random_uuid();
BEGIN
  v_result := public.rpc_ai_execution_authorize(
    'token-a','get_students','rpc_get_students','students.view',
    null,null,v_digest,v_key
  );
  IF v_result->>'ok' IS DISTINCT FROM 'true'
     OR v_result->>'proof_id' IS NULL
     OR v_result->>'action_digest' IS DISTINCT FROM v_digest
     OR v_result->>'execution_idempotency_key' IS DISTINCT FROM v_key THEN
    RAISE EXCEPTION 'Non-confirmation authorization must persist and return its proof binding: %',v_result;
  END IF;

  v_result := public.rpc_ai_execution_reserve(
    'token-a',v_key,v_correlation,'get_students','rpc_get_students',v_digest
  );
  IF v_result->>'ok' IS DISTINCT FROM 'true'
     OR v_result->>'reserved' IS DISTINCT FROM 'true'
     OR v_result->>'status' IS DISTINCT FROM 'reserved' THEN
    RAISE EXCEPTION 'Valid non-confirmation proof must reserve exactly once: %',v_result;
  END IF;

  v_result := public.rpc_ai_execution_complete(
    'token-a',v_key,jsonb_build_object('outcome','success'),true
  );
  IF v_result->>'ok' IS DISTINCT FROM 'true'
     OR v_result->>'status' IS DISTINCT FROM 'completed' THEN
    RAISE EXCEPTION 'Proof-bound completion must succeed: %',v_result;
  END IF;

  v_result := public.rpc_ai_execution_reserve(
    'token-a',v_key,gen_random_uuid(),'get_students','rpc_get_students',v_digest
  );
  IF v_result->>'ok' IS DISTINCT FROM 'true'
     OR v_result->>'replayed' IS DISTINCT FROM 'true'
     OR v_result->>'status' IS DISTINCT FROM 'completed'
     OR v_result->>'reserved' IS DISTINCT FROM 'false' THEN
    RAISE EXCEPTION 'Completed reservation replay must not execute again: %',v_result;
  END IF;

  v_result := public.rpc_ai_execution_reserve(
    'token-b',v_key,gen_random_uuid(),'get_students','rpc_get_students',v_digest
  );
  PERFORM private.assert_ai_auth_error(v_result,'authorization_proof_missing_or_invalid');

  v_result := public.rpc_ai_execution_reserve(
    'token-a',v_key,gen_random_uuid(),'get_students','rpc_get_students',repeat('8',64)
  );
  PERFORM private.assert_ai_auth_error(v_result,'authorization_proof_missing_or_invalid');
END
$proof_nonconfirmation$;

-- Permission revocation between authorization and reserve must invalidate the proof.
DO $proof_permission_recheck$
DECLARE
  v_result jsonb;
  v_digest text := repeat('7',64);
  v_key text := 'ai-noconfirm-revoked-001';
BEGIN
  v_result := public.rpc_ai_execution_authorize(
    'token-a','get_students','rpc_get_students','students.view',
    null,null,v_digest,v_key
  );
  IF v_result->>'ok' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'Expected proof issuance before permission revocation: %',v_result;
  END IF;

  DELETE FROM private.ai_test_permission_grants
   WHERE session_token='token-a' AND permission_key='students.view';

  v_result := public.rpc_ai_execution_reserve(
    'token-a',v_key,gen_random_uuid(),'get_students','rpc_get_students',v_digest
  );
  PERFORM private.assert_ai_auth_error(v_result,'permission_revoked');

  INSERT INTO private.ai_test_permission_grants(session_token,permission_key,class_name,subject_id)
  VALUES('token-a','students.view',null,null);
END
$proof_permission_recheck$;

-- Confirmation authorization must create a proof in the same transaction as the claim.
DO $proof_confirmation$
DECLARE
  v_result jsonb;
  v_retained text;
  v_sensitive_canary text := 'SCMS_PII_CANARY_DO_NOT_PERSIST_7F31';
  v_digest text := repeat('6',64);
  v_key text := private.ai_test_execution_key('token-a','confirm-concurrent',repeat('6',64));
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM private.ai_execution_authorization_proofs
     WHERE idempotency_key=v_key
       AND confirmation_id='confirm-concurrent'
       AND authorization_source='confirmation'
       AND session_id=encode(extensions.digest('token-a','sha256'),'hex')
  ) THEN
    RAISE EXCEPTION 'Confirmed authorization claim must atomically persist a tenant/session-bound proof';
  END IF;

  v_result := public.rpc_ai_execution_reserve(
    'token-a',v_key,gen_random_uuid(),'delete_student','rpc_delete_student',v_digest
  );
  IF v_result->>'ok' IS DISTINCT FROM 'true'
     OR v_result->>'reserved' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'Confirmed proof must permit one exact reservation: %',v_result;
  END IF;

  v_result := public.rpc_ai_execution_complete(
    'token-a',v_key,jsonb_build_object(
      'outcome','failure',
      'student_name',v_sensitive_canary,
      'nested',jsonb_build_object('parent_phone',v_sensitive_canary)
    ),false
  );
  IF v_result->>'ok' IS DISTINCT FROM 'false'
     OR v_result->>'status' IS DISTINCT FROM 'failed' THEN
    RAISE EXCEPTION 'Business failure must persist as terminal failed status: %',v_result;
  END IF;

  SELECT result::text INTO v_retained
    FROM private.ai_execution_idempotency
   WHERE idempotency_key=v_key;
  IF v_retained IS NULL OR position(v_sensitive_canary in v_retained)>0 THEN
    RAISE EXCEPTION 'Caller-controlled business payload must not be retained in idempotency result: %',v_retained;
  END IF;

  SELECT payload::text INTO v_retained
    FROM public.audit_log
   WHERE idempotency_key=v_key;
  IF v_retained IS NULL OR position(v_sensitive_canary in v_retained)>0 THEN
    RAISE EXCEPTION 'Caller-controlled business payload must not be retained in audit log: %',v_retained;
  END IF;

  v_result := public.rpc_ai_execution_reserve(
    'token-a',v_key,gen_random_uuid(),'delete_student','rpc_delete_student',v_digest
  );
  IF v_result->>'ok' IS DISTINCT FROM 'false'
     OR v_result->>'status' IS DISTINCT FROM 'failed'
     OR v_result->>'error' IS DISTINCT FROM 'execution_already_failed' THEN
    RAISE EXCEPTION 'Failed execution must never replay as a successful reservation: %',v_result;
  END IF;

  v_result := public.rpc_ai_execution_complete(
    'token-a',v_key,jsonb_build_object('outcome','success'),true
  );
  IF v_result->>'ok' IS DISTINCT FROM 'false'
     OR v_result->>'status' IS DISTINCT FROM 'failed' THEN
    RAISE EXCEPTION 'Failed completion replay must preserve the terminal failed state: %',v_result;
  END IF;
END
$proof_confirmation$;

DO $proof_acl$
BEGIN
  IF has_table_privilege('anon','private.ai_execution_authorization_proofs','SELECT')
     OR has_table_privilege('authenticated','private.ai_execution_authorization_proofs','SELECT')
     OR has_table_privilege('service_role','private.ai_execution_authorization_proofs','SELECT') THEN
    RAISE EXCEPTION 'Direct proof-table reads must remain unavailable to browser/service roles';
  END IF;
END
$proof_acl$;

SELECT 'PASS: two-phase authorization, proof persistence, reserve/complete binding, failure replay and tenant isolation' AS result;
