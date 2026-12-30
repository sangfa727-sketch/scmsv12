-- Add immutable audit events to Incident create, update, and delete operations.
-- Free-text descriptions/action notes are intentionally excluded from audit payloads.
CREATE OR REPLACE FUNCTION public.rpc_save_incident(
  p_session_token text, p_student_id text, p_name_en text, p_class text,
  p_type text, p_severity text, p_description text, p_action_taken text,
  p_parent_notified boolean, p_date date
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $function$
DECLARE
  v_sess record;
  v_student record;
  v_row record;
  v_class text;
BEGIN
  SELECT s.teacher_id, s.school_id
    INTO v_sess
    FROM public.app_web_sessions s
    JOIN public.teachers t
      ON t.teacher_id = s.teacher_id AND t.school_id = s.school_id
   WHERE s.session_token = p_session_token
     AND s.expires_at > now()
     AND t.status = 'active'
   LIMIT 1;

  IF v_sess IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_session');
  END IF;

  SELECT student_id, class
    INTO v_student
    FROM public.students
   WHERE student_id = p_student_id AND school_id = v_sess.school_id
   LIMIT 1;

  IF v_student IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'student_not_found');
  END IF;

  v_class := coalesce(nullif(trim(v_student.class), ''), nullif(trim(p_class), ''));
  IF NOT private.web_has_permission(p_session_token, 'incident.create', v_class, null) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'permission_denied');
  END IF;

  INSERT INTO public.incidents(
    date, student_id, name_en, class, type, severity, description,
    action_taken, parent_notified, teacher_id, school_id, "timestamp"
  )
  VALUES (
    coalesce(p_date, current_date), p_student_id, p_name_en, v_student.class,
    coalesce(p_type, 'Other'), coalesce(p_severity, 'Info'), p_description,
    p_action_taken, coalesce(p_parent_notified, false), v_sess.teacher_id,
    v_sess.school_id, now()
  )
  RETURNING * INTO v_row;

  INSERT INTO public.audit_log(source, actor, action, school_id, payload)
  VALUES (
    'web', v_sess.teacher_id, 'incident.create', v_sess.school_id,
    jsonb_build_object(
      'incident_id', v_row.id,
      'student_id', v_row.student_id,
      'class', v_row.class,
      'type', v_row.type,
      'severity', v_row.severity,
      'date', v_row.date
    )
  );

  RETURN jsonb_build_object('ok', true, 'incident', to_jsonb(v_row));
END;
$function$;

CREATE OR REPLACE FUNCTION public.rpc_update_incident(
  p_session_token text, p_id bigint, p_type text, p_severity text,
  p_description text, p_action_taken text, p_parent_notified boolean
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $function$
DECLARE
  v_sess record;
  v_before record;
  v_row record;
  v_changed_fields text[];
BEGIN
  SELECT s.teacher_id, s.school_id
    INTO v_sess
    FROM public.app_web_sessions s
    JOIN public.teachers t
      ON t.teacher_id = s.teacher_id AND t.school_id = s.school_id
   WHERE s.session_token = p_session_token
     AND s.expires_at > now()
     AND t.status = 'active'
   LIMIT 1;

  IF v_sess IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_session');
  END IF;

  SELECT * INTO v_before
    FROM public.incidents
   WHERE id = p_id AND school_id = v_sess.school_id
   LIMIT 1;

  IF v_before IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'not_found');
  END IF;

  IF NOT private.web_has_permission(
    p_session_token, 'incident.edit', nullif(trim(v_before.class), ''), null
  ) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'permission_denied');
  END IF;

  UPDATE public.incidents
     SET type = coalesce(p_type, type),
         severity = coalesce(p_severity, severity),
         description = p_description,
         action_taken = p_action_taken,
         parent_notified = coalesce(p_parent_notified, parent_notified)
   WHERE id = p_id AND school_id = v_sess.school_id
   RETURNING * INTO v_row;

  v_changed_fields := array_remove(ARRAY[
    CASE WHEN v_before.type IS DISTINCT FROM v_row.type THEN 'type' END,
    CASE WHEN v_before.severity IS DISTINCT FROM v_row.severity THEN 'severity' END,
    CASE WHEN v_before.description IS DISTINCT FROM v_row.description THEN 'description' END,
    CASE WHEN v_before.action_taken IS DISTINCT FROM v_row.action_taken THEN 'action_taken' END,
    CASE WHEN v_before.parent_notified IS DISTINCT FROM v_row.parent_notified THEN 'parent_notified' END
  ], NULL);

  INSERT INTO public.audit_log(source, actor, action, school_id, payload)
  VALUES (
    'web', v_sess.teacher_id, 'incident.update', v_sess.school_id,
    jsonb_build_object(
      'incident_id', v_row.id,
      'student_id', v_row.student_id,
      'class', v_row.class,
      'changed_fields', to_jsonb(v_changed_fields),
      'before', jsonb_build_object(
        'type', v_before.type,
        'severity', v_before.severity,
        'parent_notified', v_before.parent_notified
      ),
      'after', jsonb_build_object(
        'type', v_row.type,
        'severity', v_row.severity,
        'parent_notified', v_row.parent_notified
      )
    )
  );

  RETURN jsonb_build_object('ok', true, 'incident', to_jsonb(v_row));
END;
$function$;

CREATE OR REPLACE FUNCTION public.rpc_delete_incident(p_session_token text, p_id bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $function$
DECLARE
  v_sess record;
  v_row record;
BEGIN
  SELECT s.teacher_id, s.school_id
    INTO v_sess
    FROM public.app_web_sessions s
    JOIN public.teachers t
      ON t.teacher_id = s.teacher_id AND t.school_id = s.school_id
   WHERE s.session_token = p_session_token
     AND s.expires_at > now()
     AND t.status = 'active'
   LIMIT 1;

  IF v_sess IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_session');
  END IF;

  SELECT * INTO v_row
    FROM public.incidents
   WHERE id = p_id AND school_id = v_sess.school_id
   LIMIT 1;

  IF v_row IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'not_found');
  END IF;

  IF NOT private.web_has_permission(
    p_session_token, 'incident.delete', nullif(trim(v_row.class), ''), null
  ) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'permission_denied');
  END IF;

  -- Write the audit event before deletion; both statements commit or roll back together.
  INSERT INTO public.audit_log(source, actor, action, school_id, payload)
  VALUES (
    'web', v_sess.teacher_id, 'incident.delete', v_sess.school_id,
    jsonb_build_object(
      'incident_id', v_row.id,
      'student_id', v_row.student_id,
      'class', v_row.class,
      'type', v_row.type,
      'severity', v_row.severity,
      'date', v_row.date
    )
  );

  DELETE FROM public.incidents
   WHERE id = p_id AND school_id = v_sess.school_id;

  RETURN jsonb_build_object('ok', true);
END;
$function$;

-- Preserve the existing browser RPC boundary and grants.
REVOKE ALL ON FUNCTION public.rpc_save_incident(text,text,text,text,text,text,text,text,boolean,date) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.rpc_update_incident(text,bigint,text,text,text,text,boolean) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.rpc_delete_incident(text,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.rpc_save_incident(text,text,text,text,text,text,text,text,boolean,date) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.rpc_update_incident(text,bigint,text,text,text,text,boolean) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.rpc_delete_incident(text,bigint) TO anon, authenticated, service_role;
