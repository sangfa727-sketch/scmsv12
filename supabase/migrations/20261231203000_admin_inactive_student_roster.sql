BEGIN;

-- The legacy roster RPC intentionally remains Active-only for every existing
-- caller. This additional endpoint exposes archived roster rows only to the
-- school Admin / Super Admin and never returns Pending admissions.
CREATE OR REPLACE FUNCTION public.rpc_get_students_admin(
  p_session_token text,
  p_status text DEFAULT 'Inactive'
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_sess record;
  v_rows jsonb;
  v_status text := lower(trim(coalesce(p_status, '')));
BEGIN
  SELECT s.school_id, s.teacher_id, s.role
    INTO v_sess
    FROM public.app_web_sessions AS s
    JOIN public.teachers AS t
      ON t.teacher_id = s.teacher_id
     AND t.school_id = s.school_id
     AND t.role = s.role
     AND t.status = 'active'
    JOIN public.schools AS sc
      ON sc.school_id = s.school_id
     AND lower(trim(sc.status)) = 'active'
   WHERE s.session_token = p_session_token
     AND s.expires_at > now()
   LIMIT 1;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_session');
  END IF;

  IF lower(trim(v_sess.role)) NOT IN ('admin', 'super_admin') THEN
    RETURN jsonb_build_object('ok', false, 'error', 'forbidden');
  END IF;

  IF NOT coalesce(
    private.web_has_permission(p_session_token, 'students.view', null, null),
    false
  ) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'permission_denied');
  END IF;

  IF v_status NOT IN ('inactive', 'all') THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_status');
  END IF;

  SELECT coalesce(
    jsonb_agg(
      jsonb_build_object(
        'student_id', x.student_id,
        'name_mm', x.name_mm,
        'name_en', x.name_en,
        'name_local', x.name_local,
        'class', x.class,
        'grade', x.grade,
        'gender', x.gender,
        'date_of_birth', x.date_of_birth,
        'status', x.status,
        'parent_name', x.parent_name,
        'parent_tg_id', x.parent_tg_id,
        'parent_phone', x.parent_phone,
        'parent_phone2', x.parent_phone2,
        'parent_email', x.parent_email,
        'photo_url', x.photo_url,
        'home_color', x.home_color
      )
      ORDER BY x.class, x.name_en
    ),
    '[]'::jsonb
  )
    INTO v_rows
    FROM public.students AS x
   WHERE x.school_id = v_sess.school_id
     AND lower(trim(x.status)) IN ('active', 'inactive')
     AND (v_status = 'all' OR lower(trim(x.status)) = 'inactive');

  RETURN jsonb_build_object('ok', true, 'rows', v_rows);
END;
$function$;

REVOKE ALL ON FUNCTION public.rpc_get_students_admin(text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.rpc_get_students_admin(text, text)
  TO anon, authenticated, service_role;

COMMIT;
