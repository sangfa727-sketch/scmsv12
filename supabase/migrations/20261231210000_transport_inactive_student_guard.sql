BEGIN;

-- Prevent archived students from receiving new or changed transport assignments.
-- Lock the student row so a concurrent deactivation cannot race this check.
CREATE OR REPLACE FUNCTION public.rpc_assign_student_transport(
  p_session_token text,
  p_student_id text,
  p_route_id bigint,
  p_pickup_stop text DEFAULT NULL::text,
  p_pickup_time time without time zone DEFAULT NULL::time without time zone,
  p_dropoff_time time without time zone DEFAULT NULL::time without time zone,
  p_notes text DEFAULT NULL::text
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_sess record;
  v_student record;
  v_row record;
BEGIN
  SELECT s.teacher_id, s.school_id, s.role
    INTO v_sess
    FROM public.app_web_sessions AS s
    JOIN public.teachers AS t
      ON t.teacher_id = s.teacher_id
     AND t.school_id = s.school_id
     AND t.role = s.role
   WHERE s.session_token = p_session_token
     AND s.expires_at > now()
     AND t.status = 'active'
   LIMIT 1;

  IF v_sess IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_session');
  END IF;

  SELECT st.student_id, st.school_id, st.status, st.class
    INTO v_student
    FROM public.students AS st
   WHERE st.student_id = p_student_id
     AND st.school_id = v_sess.school_id
   FOR UPDATE;

  IF v_student IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'student_not_found');
  END IF;

  IF lower(trim(coalesce(v_student.status, ''))) <> 'active' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'student_not_active');
  END IF;

  IF NOT private.web_has_student_permission(
    p_session_token, 'students.edit', p_student_id
  ) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'permission_denied');
  END IF;

  IF NOT EXISTS (
    SELECT 1
      FROM public.transport_routes AS r
     WHERE r.id = p_route_id
       AND r.school_id = v_sess.school_id
  ) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'route_not_found');
  END IF;

  INSERT INTO public.student_transport (
    student_id, school_id, route_id, pickup_stop, pickup_time, dropoff_time, notes
  )
  VALUES (
    p_student_id, v_sess.school_id, p_route_id,
    nullif(trim(p_pickup_stop), ''), p_pickup_time, p_dropoff_time,
    nullif(trim(p_notes), '')
  )
  ON CONFLICT (student_id) DO UPDATE SET
    route_id = EXCLUDED.route_id,
    pickup_stop = EXCLUDED.pickup_stop,
    pickup_time = EXCLUDED.pickup_time,
    dropoff_time = EXCLUDED.dropoff_time,
    notes = EXCLUDED.notes
  RETURNING * INTO v_row;

  RETURN jsonb_build_object('ok', true, 'assignment', to_jsonb(v_row));
END;
$function$;

REVOKE ALL ON FUNCTION public.rpc_assign_student_transport(
  text, text, bigint, text, time without time zone, time without time zone, text
) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.rpc_assign_student_transport(
  text, text, bigint, text, time without time zone, time without time zone, text
) TO anon, authenticated, service_role;

COMMIT;
