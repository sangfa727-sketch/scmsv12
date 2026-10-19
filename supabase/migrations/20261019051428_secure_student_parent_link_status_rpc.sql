-- Return only the Parent Telegram link fields needed by the student-management UI.
-- Supports both web sessions and linked Telegram/TWA sessions without granting
-- browser roles direct SELECT access to public.students.

BEGIN;

CREATE OR REPLACE FUNCTION public.rpc_get_student_parent_link_status(
  p_session_token text,
  p_token text,
  p_student_id text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'private', 'pg_temp'
AS $function$
DECLARE
  v_sess record;
  v_student record;
BEGIN
  IF nullif(trim(p_student_id), '') IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'student_id_required');
  END IF;

  -- Require exactly one authentication mechanism; never prefer one token silently.
  IF (nullif(trim(p_session_token), '') IS NOT NULL)
     = (nullif(trim(p_token), '') IS NOT NULL) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_session');
  END IF;

  IF nullif(trim(p_session_token), '') IS NOT NULL THEN
    SELECT s.teacher_id, s.school_id, s.role
      INTO v_sess
      FROM public.app_web_sessions s
      JOIN public.teachers t
        ON t.teacher_id = s.teacher_id
       AND t.school_id = s.school_id
       AND t.role = s.role
       AND lower(t.status) = 'active'
      JOIN public.schools sc
        ON sc.school_id = s.school_id
       AND lower(sc.status) = 'active'
     WHERE s.session_token = p_session_token
       AND s.expires_at > now()
     LIMIT 1;

    IF v_sess IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'error', 'invalid_session');
    END IF;

    IF private.web_has_student_permission(
      p_session_token, 'students.view', p_student_id
    ) IS NOT TRUE THEN
      RETURN jsonb_build_object('ok', false, 'error', 'permission_denied');
    END IF;
  ELSE
    SELECT t.teacher_id, t.school_id, t.role
      INTO v_sess
      FROM public.app_sessions a
      JOIN public.teachers t
        ON t.teacher_id = a.teacher_id
       AND t.school_id = a.school_id
       AND t.telegram_id = a.telegram_id
       AND lower(t.status) = 'active'
      JOIN public.schools sc
        ON sc.school_id = t.school_id
       AND lower(sc.status) = 'active'
     WHERE a.token = p_token
       AND a.status = 'linked'
       AND length(a.token) >= 32
     LIMIT 1;

    IF v_sess IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'error', 'invalid_session');
    END IF;
  END IF;

  SELECT st.parent_tg_id, st.parent_name, st.class
    INTO v_student
    FROM public.students st
   WHERE st.student_id = p_student_id
     AND st.school_id = v_sess.school_id
     AND lower(st.status) = 'active'
   LIMIT 1;

  IF v_student IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'not_found');
  END IF;

  -- Native/TWA sessions use the same school + class assignment boundary as
  -- the manual student roster. Do not expose another class/school's link data.
  IF nullif(trim(p_session_token), '') IS NULL THEN
    IF lower(coalesce(v_sess.role, '')) IN (
      'admin', 'super_admin', 'school_coordinator', 'administrative_assistant'
    ) THEN
      NULL;
    ELSIF lower(coalesce(v_sess.role, '')) IN (
      'teacher', 'senior_teacher', 'assistant_teacher'
    ) THEN
      IF NOT EXISTS (
        SELECT 1
          FROM public.teacher_class_assignments a
         WHERE a.school_id = v_sess.school_id
           AND a.teacher_id = v_sess.teacher_id
           AND a.class_name = trim(v_student.class)
           AND a.is_active = true
      ) THEN
        -- Do not reveal whether an out-of-scope class/student ID exists.
        RETURN jsonb_build_object('ok', false, 'error', 'not_found');
      END IF;
    ELSE
      RETURN jsonb_build_object('ok', false, 'error', 'permission_denied');
    END IF;
  END IF;

  RETURN jsonb_build_object(
    'ok', true,
    'parent_tg_id', v_student.parent_tg_id,
    'parent_name', v_student.parent_name
  );
END
$function$;

REVOKE ALL ON FUNCTION public.rpc_get_student_parent_link_status(text, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.rpc_get_student_parent_link_status(text, text, text) TO anon, authenticated;

COMMIT;
