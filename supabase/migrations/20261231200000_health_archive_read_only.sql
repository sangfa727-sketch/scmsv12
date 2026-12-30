-- Preserve historical Health reads for archived students while blocking writes.
-- Health records remain available for authorized historical review after deactivation.
BEGIN;

CREATE OR REPLACE FUNCTION private.web_has_health_student_permission(
  p_session_token text,
  p_permission_key text,
  p_student_id text
) RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $function$
DECLARE
  v_sess record;
  v_student record;
  v_scope text;
  v_role_allowed boolean;
  v_override boolean;
BEGIN
  IF nullif(trim(p_session_token), '') IS NULL
     OR p_permission_key NOT IN ('health.view', 'health.edit')
     OR nullif(trim(p_student_id), '') IS NULL THEN
    RETURN false;
  END IF;

  SELECT s.teacher_id, s.school_id, s.role
    INTO v_sess
    FROM public.app_web_sessions s
    JOIN public.teachers t
      ON t.teacher_id = s.teacher_id
     AND t.school_id = s.school_id
     AND t.role = s.role
   WHERE s.session_token = p_session_token
     AND s.expires_at > now()
     AND t.status = 'active'
   LIMIT 1;

  IF v_sess IS NULL THEN
    RETURN false;
  END IF;

  SELECT st.student_id, st.school_id,
         nullif(trim(st.class), '') AS class_name,
         st.status
    INTO v_student
    FROM public.students st
   WHERE st.student_id = p_student_id
     AND st.school_id = v_sess.school_id
   LIMIT 1;

  IF v_student IS NULL OR v_student.class_name IS NULL THEN
    RETURN false;
  END IF;

  -- Inactive students retain read-only access to their existing Health history.
  -- Any mutation (profile, vaccination, or visit) requires reactivation first.
  IF p_permission_key = 'health.edit'
     AND lower(trim(COALESCE(v_student.status, ''))) = 'inactive' THEN
    RETURN false;
  END IF;

  SELECT pd.scope_type INTO v_scope
    FROM public.permission_definitions pd
   WHERE pd.permission_key = p_permission_key
     AND pd.is_active = true;

  IF v_scope IS DISTINCT FROM 'class' THEN
    RETURN false;
  END IF;

  SELECT rp.allowed INTO v_role_allowed
    FROM public.role_permissions rp
   WHERE rp.role = v_sess.role
     AND rp.permission_key = p_permission_key;

  SELECT tp.allowed INTO v_override
    FROM public.teacher_permissions tp
   WHERE tp.school_id = v_sess.school_id
     AND tp.teacher_id = v_sess.teacher_id
     AND tp.permission_key = p_permission_key
     AND tp.scope_type = 'class'
     AND tp.class_name = v_student.class_name
     AND tp.subject_id IS NULL
   ORDER BY tp.updated_at DESC, tp.id DESC
   LIMIT 1;

  IF v_override IS false THEN
    RETURN false;
  END IF;

  IF COALESCE(v_override, v_role_allowed, false) IS false THEN
    RETURN false;
  END IF;

  IF v_sess.role IN ('admin', 'super_admin') THEN
    RETURN true;
  END IF;

  IF v_sess.role IN ('school_coordinator', 'administrative_assistant') THEN
    RETURN true;
  END IF;

  IF v_sess.role IN ('teacher', 'senior_teacher', 'assistant_teacher') THEN
    RETURN EXISTS (
      SELECT 1
        FROM public.teacher_class_assignments a
       WHERE a.school_id = v_sess.school_id
         AND a.teacher_id = v_sess.teacher_id
         AND a.class_name = v_student.class_name
         AND a.is_active = true
    );
  END IF;

  RETURN false;
END;
$function$;

REVOKE ALL ON FUNCTION private.web_has_health_student_permission(text,text,text)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.web_has_health_student_permission(text,text,text)
  TO postgres;

COMMIT;
