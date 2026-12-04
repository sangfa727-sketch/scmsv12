-- Revoke every other web session after a teacher changes their password.
-- Preserve the session used to perform the change so the user can continue safely.
BEGIN;

CREATE OR REPLACE FUNCTION public.rpc_change_password(
  p_session_token text,
  p_old_password text,
  p_new_password text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
DECLARE
  v_sess record;
  v_teacher record;
BEGIN
  SELECT s.teacher_id, s.school_id, s.role AS session_role,
         t.school_id AS teacher_school_id, t.status, t.role AS teacher_role,
         t.must_change_password
    INTO v_sess
    FROM public.app_web_sessions s
    JOIN public.teachers t ON t.teacher_id = s.teacher_id
   WHERE s.session_token = p_session_token
     AND s.expires_at > now()
   LIMIT 1
   FOR UPDATE OF s, t;

  IF v_sess IS NULL
     OR v_sess.status <> 'active'
     OR v_sess.school_id IS DISTINCT FROM v_sess.teacher_school_id
     OR v_sess.session_role IS DISTINCT FROM v_sess.teacher_role THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_session');
  END IF;

  SELECT teacher_id, password_hash, must_change_password
    INTO v_teacher
    FROM public.teachers
   WHERE teacher_id = v_sess.teacher_id
     AND school_id = v_sess.school_id;

  IF v_teacher IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_session');
  END IF;

  IF NOT COALESCE(v_teacher.must_change_password, false) THEN
    IF v_teacher.password_hash IS NULL
       OR (v_teacher.password_hash = extensions.crypt(COALESCE(p_old_password, ''), v_teacher.password_hash)) IS NOT TRUE THEN
      RETURN jsonb_build_object('ok', false, 'error', 'wrong_old_password',
        'message', 'အရင် password မှားနေပါတယ်');
    END IF;
  END IF;

  UPDATE public.teachers
     SET password_hash = public._scms_hash_password(p_new_password),
         must_change_password = false,
         password_changed_at = now()
   WHERE teacher_id = v_sess.teacher_id
     AND school_id = v_sess.school_id;

  -- Password changes invalidate all other devices/sessions for this teacher.
  -- Keep only the authenticated session that submitted this password change.
  DELETE FROM public.app_web_sessions
   WHERE teacher_id = v_sess.teacher_id
     AND session_token <> p_session_token;

  RETURN jsonb_build_object('ok', true,
    'message', 'Password ပြောင်းပြီးပါပြီ');
END;
$function$;

COMMIT;
