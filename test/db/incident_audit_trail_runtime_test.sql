\set ON_ERROR_STOP on

DO $roles$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='anon') THEN CREATE ROLE anon NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='authenticated') THEN CREATE ROLE authenticated NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='service_role') THEN CREATE ROLE service_role NOLOGIN; END IF;
END;
$roles$;

CREATE SCHEMA IF NOT EXISTS private;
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
CREATE TABLE public.students (
  student_id text PRIMARY KEY,
  school_id text NOT NULL,
  class text
);
CREATE TABLE public.incidents (
  id bigserial PRIMARY KEY,
  "timestamp" timestamptz,
  date date NOT NULL,
  student_id text NOT NULL,
  name_en text,
  class text,
  type text,
  severity text,
  description text,
  action_taken text,
  parent_notified boolean,
  notif_time timestamptz,
  teacher_id text,
  school_id text NOT NULL
);
CREATE TABLE public.audit_log (
  id bigserial PRIMARY KEY,
  ts timestamptz NOT NULL DEFAULT now(),
  source text,
  actor text,
  action text,
  school_id text,
  payload jsonb,
  correlation_id uuid,
  idempotency_key text
);

CREATE OR REPLACE FUNCTION private.web_has_permission(
  p_session_token text, p_permission_key text, p_class text, p_subject_id bigint
)
RETURNS boolean
LANGUAGE sql
STABLE
AS $$
  SELECT EXISTS (
    SELECT 1
      FROM public.app_web_sessions s
     WHERE s.session_token = p_session_token
       AND s.expires_at > now()
       AND (
         (s.teacher_id = 'TEACHER-A' AND s.school_id = 'SCHOOL-A'
           AND p_class = 'Class A'
           AND p_permission_key IN ('incident.create','incident.edit'))
         OR
         (s.teacher_id = 'ADMIN-A' AND s.school_id = 'SCHOOL-A'
           AND p_class = 'Class A'
           AND p_permission_key IN ('incident.create','incident.edit','incident.delete'))
       )
  );
$$;

INSERT INTO public.teachers(teacher_id,school_id,role,status) VALUES
 ('TEACHER-A','SCHOOL-A','teacher','active'),
 ('ADMIN-A','SCHOOL-A','admin','active'),
 ('TEACHER-B','SCHOOL-B','teacher','active');
INSERT INTO public.app_web_sessions(session_token,teacher_id,school_id,role,expires_at) VALUES
 ('token-teacher-a','TEACHER-A','SCHOOL-A','teacher',now()+interval '1 hour'),
 ('token-admin-a','ADMIN-A','SCHOOL-A','admin',now()+interval '1 hour'),
 ('token-teacher-b','TEACHER-B','SCHOOL-B','teacher',now()+interval '1 hour');
INSERT INTO public.students(student_id,school_id,class) VALUES
 ('STU-A','SCHOOL-A','Class A'),
 ('STU-FAIL','SCHOOL-A','Class A'),
 ('STU-B','SCHOOL-B','Class A');

\ir ../../supabase/migrations/20261230200000_incident_audit_trail.sql

DO $assert$
DECLARE
  v_result jsonb;
  v_incident_id bigint;
  v_count integer;
BEGIN
  -- Authorized create writes the incident and its audit event atomically.
  v_result := public.rpc_save_incident(
    'token-teacher-a','STU-A','Student A','Class A','Injury','High',
    'private description','first aid',true,current_date
  );
  IF coalesce((v_result->>'ok')::boolean,false) IS NOT TRUE THEN
    RAISE EXCEPTION 'authorized create failed: %', v_result;
  END IF;
  v_incident_id := (v_result->'incident'->>'id')::bigint;
  IF NOT EXISTS (
    SELECT 1 FROM public.audit_log
     WHERE action='incident.create' AND actor='TEACHER-A'
       AND school_id='SCHOOL-A'
       AND payload->>'incident_id'=v_incident_id::text
       AND payload->>'student_id'='STU-A'
       AND payload->>'severity'='High'
  ) THEN RAISE EXCEPTION 'create audit event missing or incomplete'; END IF;
  IF EXISTS (
    SELECT 1 FROM public.audit_log
     WHERE payload::text ILIKE '%private description%'
        OR payload::text ILIKE '%first aid%'
  ) THEN RAISE EXCEPTION 'free-text health/incident notes leaked into audit payload'; END IF;

  -- Edit logs field names and safe before/after values, not free-text content.
  v_result := public.rpc_update_incident(
    'token-teacher-a',v_incident_id,'Injury','Medium',
    'updated private description','updated action',false
  );
  IF coalesce((v_result->>'ok')::boolean,false) IS NOT TRUE THEN
    RAISE EXCEPTION 'authorized update failed: %', v_result;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.audit_log
     WHERE action='incident.update'
       AND payload->>'incident_id'=v_incident_id::text
       AND payload->'changed_fields' ? 'severity'
       AND payload->'changed_fields' ? 'description'
       AND payload->'changed_fields' ? 'action_taken'
       AND payload->'changed_fields' ? 'parent_notified'
       AND payload->'before'->>'severity'='High'
       AND payload->'after'->>'severity'='Medium'
  ) THEN RAISE EXCEPTION 'update audit event missing expected change metadata'; END IF;
  IF EXISTS (
    SELECT 1 FROM public.audit_log
     WHERE payload::text ILIKE '%updated private description%'
        OR payload::text ILIKE '%updated action%'
  ) THEN RAISE EXCEPTION 'updated free-text content leaked into audit payload'; END IF;

  -- Cross-school access is not-found, and denied delete does not mutate data.
  v_result := public.rpc_update_incident('token-teacher-b',v_incident_id,'Other','Low','x','y',false);
  IF v_result->>'error' <> 'not_found' THEN
    RAISE EXCEPTION 'cross-school update should return not_found, got %', v_result;
  END IF;
  v_result := public.rpc_delete_incident('token-teacher-a',v_incident_id);
  IF v_result->>'error' <> 'permission_denied' THEN
    RAISE EXCEPTION 'teacher delete should be denied, got %', v_result;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.incidents WHERE id=v_incident_id) THEN
    RAISE EXCEPTION 'denied delete unexpectedly removed incident';
  END IF;

  -- Authorized delete logs the historical row before removing it.
  v_result := public.rpc_delete_incident('token-admin-a',v_incident_id);
  IF coalesce((v_result->>'ok')::boolean,false) IS NOT TRUE THEN
    RAISE EXCEPTION 'authorized delete failed: %', v_result;
  END IF;
  IF EXISTS (SELECT 1 FROM public.incidents WHERE id=v_incident_id) THEN
    RAISE EXCEPTION 'authorized delete did not remove incident';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.audit_log
     WHERE action='incident.delete'
       AND payload->>'incident_id'=v_incident_id::text
       AND payload->>'student_id'='STU-A'
       AND payload->>'severity'='Medium'
  ) THEN RAISE EXCEPTION 'delete audit event missing'; END IF;

  -- If audit persistence fails, the incident insert must roll back too.
  CREATE OR REPLACE FUNCTION public.reject_incident_audit_for_test()
  RETURNS trigger LANGUAGE plpgsql AS $$
  BEGIN
    IF NEW.action='incident.create' AND NEW.payload->>'student_id'='STU-FAIL' THEN
      RAISE EXCEPTION 'simulated audit store failure';
    END IF;
    RETURN NEW;
  END;
  $$;
  CREATE TRIGGER reject_incident_audit_for_test
    BEFORE INSERT ON public.audit_log
    FOR EACH ROW EXECUTE FUNCTION public.reject_incident_audit_for_test();

  BEGIN
    PERFORM public.rpc_save_incident(
      'token-teacher-a','STU-FAIL','Student Fail','Class A','Other','Info',
      'should roll back','none',false,current_date
    );
    RAISE EXCEPTION 'expected audit failure did not occur';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM = 'expected audit failure did not occur' THEN RAISE; END IF;
  END;

  SELECT count(*) INTO v_count FROM public.incidents WHERE student_id='STU-FAIL';
  IF v_count <> 0 THEN RAISE EXCEPTION 'incident persisted despite audit failure'; END IF;

  IF NOT has_function_privilege('anon','public.rpc_save_incident(text,text,text,text,text,text,text,text,boolean,date)','EXECUTE')
     OR NOT has_function_privilege('authenticated','public.rpc_update_incident(text,bigint,text,text,text,text,boolean)','EXECUTE')
     OR NOT has_function_privilege('service_role','public.rpc_delete_incident(text,bigint)','EXECUTE') THEN
    RAISE EXCEPTION 'existing RPC execute grants were not preserved';
  END IF;
END;
$assert$;

SELECT 'incident audit trail runtime tests: PASS' AS result;
