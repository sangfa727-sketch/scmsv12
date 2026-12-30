-- Require both an active class assignment and matching active subject assignment
-- for class_subject permissions. Keeps class/global/subject scope behavior unchanged.
-- Includes the first-login password gate already enforced in Production.
BEGIN;

CREATE OR REPLACE FUNCTION private.web_has_permission(
  p_session_token text,
  p_permission_key text,
  p_class_name text DEFAULT NULL,
  p_subject_id bigint DEFAULT NULL
) RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_teacher_id text;
  v_school_id text;
  v_role text;
  v_scope text;
  v_role_allowed boolean;
  v_override boolean;
  v_assignment boolean;
BEGIN
  IF nullif(trim(p_session_token), '') IS NULL
     OR nullif(trim(p_permission_key), '') IS NULL THEN
    RETURN false;
  END IF;

  SELECT s.teacher_id, s.school_id, s.role
    INTO v_teacher_id, v_school_id, v_role
    FROM public.app_web_sessions s
    JOIN public.teachers t
      ON t.teacher_id = s.teacher_id
     AND t.school_id = s.school_id
     AND t.role = s.role
   WHERE s.session_token = p_session_token
     AND s.expires_at > now()
     AND t.status = 'active'
     AND COALESCE(t.must_change_password, false) = false
   LIMIT 1;

  IF v_teacher_id IS NULL THEN RETURN false; END IF;

  SELECT pd.scope_type INTO v_scope
    FROM public.permission_definitions pd
   WHERE pd.permission_key = p_permission_key AND pd.is_active = true;
  IF v_scope IS NULL THEN RETURN false; END IF;

  SELECT rp.allowed INTO v_role_allowed
    FROM public.role_permissions rp
   WHERE rp.role = v_role AND rp.permission_key = p_permission_key;

  SELECT tp.allowed INTO v_override
    FROM public.teacher_permissions tp
   WHERE tp.school_id = v_school_id
     AND tp.teacher_id = v_teacher_id
     AND tp.permission_key = p_permission_key
     AND tp.scope_type = v_scope
     AND (
       (v_scope = 'global' AND tp.class_name IS NULL AND tp.subject_id IS NULL)
       OR (v_scope = 'class' AND tp.class_name = nullif(trim(p_class_name), '') AND tp.subject_id IS NULL)
       OR (v_scope = 'subject' AND tp.subject_id = p_subject_id AND tp.class_name IS NULL)
       OR (v_scope = 'class_subject' AND tp.class_name = nullif(trim(p_class_name), '') AND tp.subject_id = p_subject_id)
     )
   ORDER BY tp.updated_at DESC, tp.id DESC
   LIMIT 1;

  IF v_override IS false THEN RETURN false; END IF;
  IF coalesce(v_override, v_role_allowed, false) = false THEN RETURN false; END IF;
  IF v_role IN ('admin', 'super_admin') THEN RETURN true; END IF;

  IF v_scope = 'global' THEN
    RETURN true;
  ELSIF v_scope = 'class' THEN
    IF nullif(trim(p_class_name), '') IS NULL THEN RETURN false; END IF;
    SELECT EXISTS (
      SELECT 1 FROM public.teacher_class_assignments a
       WHERE a.school_id = v_school_id AND a.teacher_id = v_teacher_id
         AND a.class_name = trim(p_class_name) AND a.is_active = true
    ) INTO v_assignment;
  ELSIF v_scope = 'subject' THEN
    IF p_subject_id IS NULL THEN RETURN false; END IF;
    SELECT EXISTS (
      SELECT 1 FROM public.teacher_subject_assignments a
       WHERE a.school_id = v_school_id AND a.teacher_id = v_teacher_id
         AND a.subject_id = p_subject_id AND a.is_active = true
         AND (nullif(trim(p_class_name), '') IS NULL OR a.class_name = trim(p_class_name))
    ) INTO v_assignment;
  ELSIF v_scope = 'class_subject' THEN
    IF nullif(trim(p_class_name), '') IS NULL OR p_subject_id IS NULL THEN RETURN false; END IF;
    SELECT EXISTS (
      SELECT 1
        FROM public.teacher_class_assignments ca
        JOIN public.teacher_subject_assignments sa
          ON sa.school_id = ca.school_id
         AND sa.teacher_id = ca.teacher_id
         AND sa.class_name = ca.class_name
         AND sa.subject_id = p_subject_id
         AND sa.is_active = true
       WHERE ca.school_id = v_school_id
         AND ca.teacher_id = v_teacher_id
         AND ca.class_name = trim(p_class_name)
         AND ca.is_active = true
    ) INTO v_assignment;
  ELSE
    RETURN false;
  END IF;

  RETURN coalesce(v_assignment, false);
END;
$$;

REVOKE ALL ON FUNCTION private.web_has_permission(text,text,text,bigint) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.web_has_permission(text,text,text,bigint) TO postgres;

COMMIT;
