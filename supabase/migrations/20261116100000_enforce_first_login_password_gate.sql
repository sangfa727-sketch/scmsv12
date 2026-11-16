-- Enforce the first-login password-change gate at every staff web-session boundary.
-- This migration is forward-only. It preserves password change, session verification,
-- and logout so first-login users can complete the required password change.
-- No business records or existing session tokens are modified.

BEGIN;

CREATE SCHEMA IF NOT EXISTS private;

-- Shared permission checks are the common gate for the majority of Manual RPCs.
DO $shared_permission_gate$
DECLARE
  v_signature text;
  v_oid regprocedure;
  v_definition text;
  v_match text[];
  v_alias text;
  v_signatures text[] := ARRAY[
    'private.web_has_permission(text,text,text,bigint)',
    'public._billing_session(text)',
    'public._billing_admin_session(text)'
  ];
BEGIN
  FOREACH v_signature IN ARRAY v_signatures LOOP
    v_oid := to_regprocedure(v_signature);
    IF v_oid IS NULL THEN
      RAISE EXCEPTION 'Required session validator missing: %', v_signature;
    END IF;

    SELECT pg_get_functiondef(v_oid) INTO v_definition;
    IF position('must_change_password' in lower(v_definition)) > 0 THEN
      CONTINUE;
    END IF;

    v_match := regexp_match(
      v_definition,
      '([a-z_][a-z_0-9]*)\.status\s*=\s*''active''',
      'i'
    );
    IF v_match IS NULL THEN
      RAISE EXCEPTION 'Active teacher predicate missing in %', v_signature;
    END IF;
    v_alias := v_match[1];

    v_definition := regexp_replace(
      v_definition,
      format('%s\.status\s*=\s*''active''', v_alias),
      format('%s.status = ''active'' AND COALESCE(%s.must_change_password, false) = false', v_alias, v_alias),
      'i'
    );
    EXECUTE v_definition;
  END LOOP;
END;
$shared_permission_gate$;

-- Repair five custom session validators whose current live definitions do not
-- fully bind the session's tenant and/or role to the teacher's current identity.
DO $identity_binding$
DECLARE
  v_signature text;
  v_oid regprocedure;
  v_definition text;
  v_original text;
  v_signatures text[] := ARRAY[
    'public.rpc_get_monthly_summary(text,text)',
    'public.rpc_set_my_ui_prefs(text,jsonb)',
    'public.rpc_set_school_cover(text,text)',
    'public.rpc_set_school_logo(text,text)',
    'public.rpc_set_teacher_photo(text,text)'
  ];
BEGIN
  FOREACH v_signature IN ARRAY v_signatures LOOP
    v_oid := to_regprocedure(v_signature);
    IF v_oid IS NULL THEN
      RAISE EXCEPTION 'Identity-binding RPC missing: %', v_signature;
    END IF;
    SELECT pg_get_functiondef(v_oid) INTO v_definition;
    v_original := v_definition;

    IF v_signature = 'public.rpc_set_teacher_photo(text,text)' THEN
      v_definition := regexp_replace(
        v_definition,
        'AND\s+t\.school_id\s*=\s*s\.school_id',
        'AND t.school_id = s.school_id AND t.role = s.role',
        'i'
      );
    ELSE
      v_definition := regexp_replace(
        v_definition,
        'JOIN\s+public\.teachers\s+t\s+ON\s+t\.teacher_id\s*=\s*s\.teacher_id',
        'JOIN public.teachers t ON t.teacher_id = s.teacher_id AND t.school_id = s.school_id AND t.role = s.role',
        'i'
      );
    END IF;

    IF v_signature = 'public.rpc_set_my_ui_prefs(text,jsonb)' THEN
      v_definition := regexp_replace(
        v_definition,
        'SELECT\s+s\.teacher_id\s+INTO\s+v_sess',
        'SELECT s.teacher_id, s.school_id INTO v_sess',
        'i'
      );
      v_definition := regexp_replace(
        v_definition,
        'WHERE\s+teacher_id\s*=\s*v_sess\.teacher_id',
        'WHERE teacher_id = v_sess.teacher_id AND school_id = v_sess.school_id',
        'i'
      );
    END IF;

    IF v_definition = v_original THEN
      RAISE EXCEPTION 'Identity binding pattern drifted in %', v_signature;
    END IF;
    EXECUTE v_definition;
  END LOOP;
END;
$identity_binding$;

-- Patch only the first active-teacher predicate in each direct staff RPC: that
-- is the session principal lookup. Later active-teacher predicates may validate
-- recipients or target records and must not be changed.
DO $direct_staff_gate$
DECLARE
  v_signature text;
  v_oid regprocedure;
  v_definition text;
  v_match text[];
  v_alias text;
  v_patched integer := 0;
  v_signatures text[] := ARRAY[
    'public.rpc_add_health_visit(text,text,date,text,text,text)',
    'public.rpc_add_subject(text,text,text,text)',
    'public.rpc_add_term(text,text,text,integer,date,date,boolean)',
    'public.rpc_add_vaccination(text,text,text,date,text)',
    'public.rpc_admin_create_invite(text,text,text)',
    'public.rpc_admin_create_teacher(text,text,text,text,text,text)',
    'public.rpc_admin_create_teacher_v2(text,text,text,text,text,text,text)',
    'public.rpc_admin_reset_teacher_password(text,text,text)',
    'public.rpc_admin_create_teacher_card(text,text,timestamp with time zone)',
    'public.rpc_admin_deactivate_teacher(text,text)',
    'public.rpc_admin_list_invites(text)',
    'public.rpc_admin_list_teachers(text)',
    'public.rpc_admin_reactivate_teacher(text,text)',
    'public.rpc_admin_revoke_teacher_card(text,text)',
    'public.rpc_admin_set_teacher_login_name(text,text,text)',
    'public.rpc_admin_update_teacher_profile(text,text,text,text,text,text)',
    'public.rpc_chat_admin_grade_targets(text)',
    'public.rpc_chat_announcement_list(text,integer)',
    'public.rpc_chat_announcement_mark_read(text,uuid)',
    'public.rpc_chat_department_admin_set_members(text,bigint,text[])',
    'public.rpc_chat_department_admin_upsert(text,text,text,boolean)',
    'public.rpc_chat_department_list(text)',
    'public.rpc_chat_department_mark_read(text,bigint)',
    'public.rpc_chat_department_open(text,bigint,integer)',
    'public.rpc_chat_department_send(text,bigint,text)',
    'public.rpc_chat_direct_conversations(text)',
    'public.rpc_chat_direct_mark_read(text,bigint)',
    'public.rpc_chat_direct_messages(text,bigint,integer)',
    'public.rpc_chat_direct_open(text,text)',
    'public.rpc_chat_direct_send(text,bigint,text,bigint)',
    'public.rpc_chat_grade_list(text)',
    'public.rpc_chat_grade_mark_read(text,text)',
    'public.rpc_chat_grade_open(text,text,integer)',
    'public.rpc_chat_grade_send(text,text,text)',
    'public.rpc_chat_grade_targets(text)',
    'public.rpc_chat_group_create(text,text,text,text,timestamp with time zone,timestamp with time zone,jsonb)',
    'public.rpc_chat_group_list(text,text,integer)',
    'public.rpc_chat_group_mark_read(text,bigint)',
    'public.rpc_chat_group_open(text,bigint)',
    'public.rpc_chat_group_send(text,bigint,text)',
    'public.rpc_chat_inquiry_create(text,text,text,text,text)',
    'public.rpc_chat_inquiry_list(text,text,integer)',
    'public.rpc_chat_inquiry_mark_read(text,bigint)',
    'public.rpc_chat_inquiry_open(text,bigint)',
    'public.rpc_chat_inquiry_send(text,bigint,text)',
    'public.rpc_chat_inquiry_update(text,bigint,text,text)',
    'public.rpc_chat_recipient_preview(text,text,text)',
    'public.rpc_chat_staff_directory(text)',
    'public.rpc_delete_health_visit(text,bigint)',
    'public.rpc_delete_vaccination(text,bigint)',
    'public.rpc_get_chat_messages(text,text,integer)',
    'public.rpc_get_health_profile(text,text)',
    'public.rpc_get_monthly_summary(text,text)',
    'public.rpc_register_student(text,text,text,text,text,text,date,text,text,text,text)',
    'public.rpc_send_chat_message(text,text,text)',
    'public.rpc_set_my_ui_prefs(text,jsonb)',
    'public.rpc_set_school_branding(text,jsonb)',
    'public.rpc_set_school_cover(text,text)',
    'public.rpc_set_school_logo(text,text)',
    'public.rpc_set_teacher_photo(text,text)',
    'public.rpc_update_school_config_web(text,jsonb)',
    'public.rpc_upsert_health_profile(text,text,text,text,text,text,text,text,text,text,text)',
    'public.rpc_web_bootstrap(text)'
  ];
BEGIN
  FOREACH v_signature IN ARRAY v_signatures LOOP
    v_oid := to_regprocedure(v_signature);
    IF v_oid IS NULL THEN
      RAISE EXCEPTION 'Direct staff RPC missing: %', v_signature;
    END IF;

    SELECT pg_get_functiondef(v_oid) INTO v_definition;
    -- Three admin RPCs already mention must_change_password when setting
    -- the target teacher's initial/reset password. That is not a session gate.
    -- Only reject an existing alias-qualified predicate on the session teacher.
    IF v_signature NOT IN (
      'public.rpc_admin_create_teacher(text,text,text,text,text,text)',
      'public.rpc_admin_create_teacher_v2(text,text,text,text,text,text,text)',
      'public.rpc_admin_reset_teacher_password(text,text,text)'
    ) AND position('must_change_password' in lower(v_definition)) > 0 THEN
      RAISE EXCEPTION 'Unexpected existing password gate in direct RPC %', v_signature;
    END IF;

    v_match := regexp_match(
      v_definition,
      '([a-z_][a-z_0-9]*)\.status\s*=\s*''active''',
      'i'
    );
    IF v_match IS NULL THEN
      RAISE EXCEPTION 'Session active-teacher predicate missing in %', v_signature;
    END IF;
    v_alias := v_match[1];

    v_definition := regexp_replace(
      v_definition,
      format('%s\.status\s*=\s*''active''', v_alias),
      format('%s.status = ''active'' AND COALESCE(%s.must_change_password, false) = false', v_alias, v_alias),
      'i'
    );

    IF position(format('COALESCE(%s.must_change_password, false) = false', v_alias) in v_definition) = 0 THEN
      RAISE EXCEPTION 'Password gate predicate patch did not apply to %', v_signature;
    END IF;
    EXECUTE v_definition;
    v_patched := v_patched + 1;
  END LOOP;

  IF v_patched <> 63 THEN
    RAISE EXCEPTION 'Expected to harden 63 Manual staff RPCs, hardened %', v_patched;
  END IF;
END;
$direct_staff_gate$;

-- First-time password change remains available, but ordinary password changes
-- must reject NULL/empty old passwords. Lock the teacher row to serialize two
-- simultaneous password-change attempts.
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
   FOR UPDATE OF t;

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

  RETURN jsonb_build_object('ok', true,
    'message', 'Password ပြောင်းပြီးပါပြီ');
END;
$function$;

NOTIFY pgrst, 'reload schema';
COMMIT;
