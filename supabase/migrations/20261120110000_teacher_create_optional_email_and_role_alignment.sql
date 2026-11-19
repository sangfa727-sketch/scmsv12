-- Teacher creation: align optional email and operational roles with the UI, and
-- protect case-insensitive teacher IDs against concurrent duplicate inserts.
-- Existing session/tenant authorization, bcrypt hashing, function signature,
-- SECURITY DEFINER and pinned search_path remain unchanged.
-- The live table had no case-insensitive teacher-ID collisions; add the unique guard
-- so concurrent requests cannot race around the existing pre-insert duplicate check.
CREATE UNIQUE INDEX IF NOT EXISTS teachers_teacher_id_lower_uq
  ON public.teachers (lower(trim(teacher_id)));
CREATE OR REPLACE FUNCTION public.rpc_admin_create_teacher_v2(
  p_session_token text,
  p_teacher_id text,
  p_login_name text,
  p_teacher_name text,
  p_initial_pin text,
  p_role text DEFAULT 'teacher'::text,
  p_email text DEFAULT NULL::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_admin record;
  v_login_name text := trim(p_login_name);
  v_email text := nullif(lower(trim(coalesce(p_email, ''))), '');
  v_constraint text;
BEGIN
  SELECT s.teacher_id, s.school_id, s.role AS session_role, t.role AS teacher_role
    INTO v_admin
    FROM public.app_web_sessions s
    JOIN public.teachers t ON t.teacher_id = s.teacher_id
   WHERE s.session_token = p_session_token
     AND s.expires_at > now()
     AND t.status = 'active'
     AND COALESCE(t.must_change_password, false) = false
     AND s.school_id = t.school_id
     AND s.role = t.role
     AND t.role IN ('admin', 'super_admin')
   LIMIT 1;

  IF v_admin IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'not_admin', 'message', 'Admin login လိုအပ်ပါတယ်');
  END IF;

  IF p_role IS NULL OR p_role NOT IN (
    'admin', 'teacher', 'assistant_teacher', 'senior_teacher',
    'school_coordinator', 'administrative_assistant'
  ) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_role');
  END IF;

  IF p_role = 'admin' AND v_admin.teacher_role <> 'super_admin' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'insufficient_role');
  END IF;

  IF char_length(v_login_name) < 3
     OR char_length(v_login_name) > 64
     OR v_login_name !~ '^[A-Za-z0-9][A-Za-z0-9._-]*$' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_login_name');
  END IF;

  IF p_initial_pin IS NULL OR char_length(p_initial_pin) < 6 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'pin_too_short');
  END IF;

  IF v_email IS NOT NULL AND position('@' IN v_email) < 2 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_email');
  END IF;

  IF EXISTS (SELECT 1 FROM public.teachers WHERE lower(teacher_id) = lower(p_teacher_id)) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'duplicate_id', 'message', 'ဒီ Teacher ID နဲ့ account ရှိနေပါပြီ');
  END IF;

  IF EXISTS (SELECT 1 FROM public.teachers WHERE lower(login_name) = lower(v_login_name)) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'duplicate_login_name', 'message', 'ဒီ Login name ကို အသုံးပြုထားပြီးပါပြီ');
  END IF;

  IF v_email IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.teachers WHERE lower(trim(email)) = v_email
  ) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'duplicate_email', 'message', 'ဒီ email ကို အသုံးပြုထားပြီးပါပြီ');
  END IF;

  INSERT INTO public.teachers
    (teacher_id, login_name, teacher_name, school_id, status, role, email,
     password_hash, must_change_password, password_changed_at)
  VALUES
    (p_teacher_id, v_login_name, p_teacher_name, v_admin.school_id, 'active',
     p_role, v_email, public._scms_hash_password(p_initial_pin), true, now());

  RETURN jsonb_build_object(
    'ok', true,
    'teacher_id', p_teacher_id,
    'login_name', v_login_name,
    'teacher_name', p_teacher_name,
    'school_id', v_admin.school_id,
    'role', p_role,
    'message', 'Teacher account ဖန်တီးပြီးပါပြီ။ ပထမဆုံး login တွင် password ပြောင်းရပါမယ်။'
  );
EXCEPTION
  WHEN unique_violation THEN
    GET STACKED DIAGNOSTICS v_constraint = CONSTRAINT_NAME;
    IF v_constraint IN ('teachers_pkey', 'teachers_teacher_id_lower_uq') THEN
      RETURN jsonb_build_object('ok', false, 'error', 'duplicate_id');
    ELSIF v_constraint = 'teachers_login_name_lower_uq' THEN
      RETURN jsonb_build_object('ok', false, 'error', 'duplicate_login_name');
    ELSIF v_constraint = 'teachers_email_ci_unique_idx' THEN
      RETURN jsonb_build_object('ok', false, 'error', 'duplicate_email');
    END IF;
    RAISE;
END;
$function$;
