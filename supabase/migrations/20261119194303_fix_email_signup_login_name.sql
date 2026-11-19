-- Fix email signup for the required teachers.login_name column.
-- Keep login_name aligned with the generated teacher_id.
-- Covers both invite redemption and new-school registration.
BEGIN;

CREATE OR REPLACE FUNCTION public.rpc_email_signup(
  p_email text,
  p_password text,
  p_teacher_name text,
  p_device_ua text DEFAULT NULL::text,
  p_invite_code text DEFAULT NULL::text,
  p_new_school_name text DEFAULT NULL::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
DECLARE
  v_invite record;
  v_school_id text;
  v_teacher_id text;
  v_token text;
BEGIN
  IF p_email IS NULL OR trim(p_email) = '' OR position('@' IN p_email) = 0 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_email',
      'message', 'Email မှားနေပါတယ်');
  END IF;

  IF p_password IS NULL OR length(p_password) < 6 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'weak_password',
      'message', 'Password အနည်းဆုံး ၆ လုံး ရှိရပါမယ်');
  END IF;

  IF p_teacher_name IS NULL OR trim(p_teacher_name) = '' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'missing_name',
      'message', 'နာမည် ထည့်ပါ');
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.teachers
    WHERE lower(email) = lower(p_email)
       OR lower(google_email) = lower(p_email)
  ) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'email_in_use',
      'message', 'ဒီ email နဲ့ account ရှိပြီးသားပါ — Sign in လုပ်ပါ');
  END IF;

  -- Join existing school via invite code.
  -- FOR UPDATE serializes concurrent redemptions of the same invite row.
  IF p_invite_code IS NOT NULL THEN
    SELECT * INTO v_invite
    FROM public.teacher_invites
    WHERE invite_code = p_invite_code
      AND redeemed_at IS NULL
      AND expires_at > now()
    LIMIT 1
    FOR UPDATE;

    IF v_invite IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'error', 'invalid_invite',
        'message', 'Invite code မှားနေတယ် (သို့) သက်တမ်းကုန်သွားပါပြီ');
    END IF;

    v_teacher_id := public._scms_new_teacher_id_for_invite(v_invite.school_id);

    INSERT INTO public.teachers
      (teacher_id, login_name, teacher_name, school_id, status, role, email,
       password_hash, must_change_password, password_changed_at)
    VALUES
      (v_teacher_id, v_teacher_id, p_teacher_name, v_invite.school_id, 'active',
       v_invite.role, p_email, public._scms_hash_password(p_password), false, now());

    UPDATE public.teacher_invites
       SET redeemed_at = now(), redeemed_by_teacher_id = v_teacher_id
     WHERE invite_code = p_invite_code;

    v_token := encode(extensions.gen_random_bytes(32), 'hex');
    INSERT INTO public.app_web_sessions (session_token, teacher_id, school_id, role, device_ua)
    VALUES (v_token, v_teacher_id, v_invite.school_id, v_invite.role, p_device_ua);

    RETURN jsonb_build_object(
      'ok', true, 'auth_mode', 'email', 'session_token', v_token,
      'teacher_id', v_teacher_id, 'login_name', v_teacher_id,
      'teacher_name', p_teacher_name, 'school_id', v_invite.school_id,
      'role', v_invite.role, 'must_change_password', false,
      'message', 'Account ချိတ်ဆက်ပြီးပါပြီ'
    );
  END IF;

  -- New school registration.
  IF p_new_school_name IS NOT NULL AND length(trim(p_new_school_name)) > 0 THEN
    SELECT public.rpc_generate_school_id() INTO v_school_id;

    INSERT INTO public.schools (school_id, school_name, status, school_email, created_at)
    VALUES (v_school_id, p_new_school_name, 'active', p_email, now());

    v_teacher_id := public._scms_new_teacher_id_for_invite(v_school_id);

    INSERT INTO public.teachers
      (teacher_id, login_name, teacher_name, school_id, status, role, email,
       password_hash, must_change_password, password_changed_at)
    VALUES
      (v_teacher_id, v_teacher_id, p_teacher_name, v_school_id, 'active',
       'admin', p_email, public._scms_hash_password(p_password), false, now());

    v_token := encode(extensions.gen_random_bytes(32), 'hex');
    INSERT INTO public.app_web_sessions (session_token, teacher_id, school_id, role, device_ua)
    VALUES (v_token, v_teacher_id, v_school_id, 'admin', p_device_ua);

    RETURN jsonb_build_object(
      'ok', true, 'auth_mode', 'email', 'session_token', v_token,
      'teacher_id', v_teacher_id, 'login_name', v_teacher_id,
      'teacher_name', p_teacher_name, 'school_id', v_school_id,
      'role', 'admin', 'must_change_password', false,
      'message', 'School အသစ် ဖန်တီးပြီး admin အဖြစ် စတင်ပါပြီ'
    );
  END IF;

  RETURN jsonb_build_object('ok', false, 'error', 'no_choice',
    'message', 'School အသစ် (သို့) invite code လိုအပ်ပါတယ်');
END;
$function$;

COMMIT;
