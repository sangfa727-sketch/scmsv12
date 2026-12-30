-- Isolated runtime test for complete, explicit attendance roster saves.
\set ON_ERROR_STOP on
CREATE SCHEMA IF NOT EXISTS extensions;
CREATE SCHEMA IF NOT EXISTS private;
CREATE OR REPLACE FUNCTION private.web_has_permission(p_token text, p_permission text, p_class text, p_student bigint)
RETURNS boolean LANGUAGE sql STABLE AS 'SELECT p_token = ''token-a'' AND p_permission = ''attendance.edit'' AND p_class = ''Grade 1'';';
DO $role_setup$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='anon') THEN CREATE ROLE anon; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='authenticated') THEN CREATE ROLE authenticated; END IF;
END $role_setup$;

CREATE TABLE public.teachers(teacher_id text primary key, school_id text not null, role text not null, status text not null);
CREATE TABLE public.app_web_sessions(
  session_token text primary key, teacher_id text not null, school_id text not null,
  role text, expires_at timestamptz not null
);
CREATE TABLE public.students(
  student_id text primary key, school_id text not null, class text not null,
  status text not null, name_en text
);
CREATE TABLE public.attendance(
  id bigserial primary key, date date, day_of_week text, student_id text, name_en text,
  class text, status text, note text, teacher_id text, school_id text, "timestamp" timestamptz
);
CREATE UNIQUE INDEX attendance_date_student_id_key ON public.attendance(date,student_id);
CREATE TABLE public.audit_log(
  id bigserial primary key, source text, actor text, action text, school_id text, payload jsonb
);

INSERT INTO teachers VALUES ('T-A','school-a','teacher','active'),('T-B','school-b','teacher','active');
INSERT INTO app_web_sessions VALUES
 ('token-a','T-A','school-a','teacher',now()+interval '1 day'),
 ('token-b','T-B','school-b','teacher',now()+interval '1 day'),
 ('token-mismatch','T-A','school-b','teacher',now()+interval '1 day');
INSERT INTO students VALUES
 ('A-1','school-a','Grade 1','Active','Student A1'),
 ('A-2','school-a','Grade 1','Active','Student A2'),
 ('A-OLD','school-a','Grade 2','Active','Moved Student'),
 ('A-INACTIVE','school-a','Grade 1','Inactive','Archived Student'),
 ('B-1','school-b','Grade 1','Active','Student B1');
INSERT INTO attendance(date,student_id,class,status,school_id)
VALUES
 (current_date,'A-1','Grade 1','A','school-a'),
 (current_date,'A-OLD','Grade 1','P','school-a'),
 (current_date,'A-INACTIVE','Grade 1','A','school-a');

\i supabase/migrations/20261217170000_attendance_complete_roster.sql
\i supabase/migrations/20261217210000_attendance_history_safe_upsert.sql

DO $attendance_test$
DECLARE v_result jsonb; v_count integer;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname='rpc_save_attendance'
      AND 'search_path=public, extensions, pg_temp'=ANY(p.proconfig)
  ) THEN
    RAISE EXCEPTION 'SECURITY DEFINER attendance RPC must pin pg_temp last in search_path';
  END IF;

  SELECT public.rpc_save_attendance('token-mismatch','Grade 1',current_date,
    '[{"student_id":"A-1","status":"P"},{"student_id":"A-2","status":"P"}]'::jsonb) INTO v_result;
  IF v_result->>'error'<>'invalid_session' THEN
    RAISE EXCEPTION 'session tenant mismatch must be rejected, got %',v_result;
  END IF;

  SELECT public.rpc_save_attendance('token-a','Grade 2',current_date,
    '[{"student_id":"A-1","status":"P"}]'::jsonb) INTO v_result;
  IF v_result->>'error'<>'permission_denied' THEN
    RAISE EXCEPTION 'unauthorized class must be rejected before roster validation, got %',v_result;
  END IF;

  SELECT public.rpc_save_attendance('token-a','Grade 1',current_date,
    '[{"student_id":"A-1","status":"P"}]'::jsonb) INTO v_result;
  IF v_result->>'error'<>'attendance_roster_incomplete' THEN
    RAISE EXCEPTION 'partial roster must be rejected, got %',v_result;
  END IF;
  SELECT count(*) INTO v_count FROM attendance WHERE school_id='school-a' AND date=current_date;
  IF v_count<>3 THEN RAISE EXCEPTION 'rejected partial save must preserve all pre-existing rows, including inactive history'; END IF;

  SELECT public.rpc_save_attendance('token-a','Grade 1',current_date,
    '[{"student_id":"A-1"},{"student_id":"A-2","status":"P"}]'::jsonb) INTO v_result;
  IF v_result->>'error'<>'attendance_status_required' THEN
    RAISE EXCEPTION 'missing status must be rejected, got %',v_result;
  END IF;

  SELECT public.rpc_save_attendance('token-a','Grade 1',current_date,
    '[{"student_id":"A-1","status":"P"},{"student_id":"A-1","status":"A"}]'::jsonb) INTO v_result;
  IF v_result->>'error'<>'duplicate_student_records' THEN
    RAISE EXCEPTION 'duplicate students must be rejected, got %',v_result;
  END IF;

  SELECT public.rpc_save_attendance('token-a','Grade 1',current_date,
    '[{"student_id":"A-1","status":"P"},{"student_id":"B-1","status":"A"}]'::jsonb) INTO v_result;
  IF v_result->>'error'<>'student_not_in_class' THEN
    RAISE EXCEPTION 'cross-school roster injection must be rejected, got %',v_result;
  END IF;

  SELECT public.rpc_save_attendance('token-a','Grade 1',current_date,
    '[{"student_id":"A-1","status":"A","note":"Excused"},{"student_id":"A-2","status":"P"}]'::jsonb) INTO v_result;
  IF v_result->>'ok'<>'true' OR (v_result->>'count')::integer<>2 THEN
    RAISE EXCEPTION 'complete roster save failed: %',v_result;
  END IF;
  SELECT count(*) INTO v_count FROM attendance WHERE school_id='school-a' AND date=current_date AND student_id IN ('A-1','A-2');
  IF v_count<>2 THEN RAISE EXCEPTION 'expected exactly two current-roster rows, got %',v_count; END IF;
  IF NOT EXISTS(SELECT 1 FROM attendance WHERE school_id='school-a' AND student_id='A-OLD' AND date=current_date AND class='Grade 1') THEN
    RAISE EXCEPTION 'existing attendance for a student now in another class must be preserved';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM attendance WHERE school_id='school-a' AND student_id='A-INACTIVE' AND date=current_date AND class='Grade 1' AND status='A') THEN
    RAISE EXCEPTION 'existing attendance history for an inactive student must be preserved';
  END IF;
  SELECT public.rpc_save_attendance('token-a','Grade 1',current_date,
    '[{"student_id":"A-1","status":"A","note":"Excused"},{"student_id":"A-2","status":"P"}]'::jsonb) INTO v_result;
  IF v_result->>'ok'<>'true' THEN RAISE EXCEPTION 'repeated save should update current roster rows: %',v_result; END IF;
  SELECT count(*) INTO v_count FROM attendance WHERE school_id='school-a' AND date=current_date AND student_id IN ('A-1','A-2');
  IF v_count<>2 THEN RAISE EXCEPTION 'repeated save must not create duplicate current-roster rows'; END IF;
  UPDATE attendance SET class='Grade 0' WHERE school_id='school-a' AND student_id='A-2' AND date=current_date;
  SELECT public.rpc_save_attendance('token-a','Grade 1',current_date,
    '[{"student_id":"A-1","status":"A"},{"student_id":"A-2","status":"P"}]'::jsonb) INTO v_result;
  IF v_result->>'error'<>'attendance_class_conflict' THEN
    RAISE EXCEPTION 'a historical row from another class must not be silently moved: %',v_result;
  END IF;
  IF NOT EXISTS(SELECT 1 FROM attendance WHERE school_id='school-a' AND student_id='A-2' AND date=current_date AND class='Grade 0') THEN
    RAISE EXCEPTION 'class-conflict rejection must preserve the historical row';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM attendance WHERE school_id='school-a' AND student_id='A-1' AND status='A' AND note='Excused') THEN
    RAISE EXCEPTION 'explicit attendance status/note not persisted';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM audit_log WHERE school_id='school-a' AND action='attendance.save') THEN
    RAISE EXCEPTION 'attendance save audit event missing';
  END IF;
  IF EXISTS(SELECT 1 FROM audit_log WHERE school_id='school-a' AND action='attendance.save' AND payload ? 'records') THEN
    RAISE EXCEPTION 'attendance audit must not duplicate student status/note payloads';
  END IF;
END $attendance_test$;
