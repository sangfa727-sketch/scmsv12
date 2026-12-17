-- Public QR resolution must not reveal data for a deactivated school.
-- The QR token remains a bearer credential; expose only the pre-authentication
-- fields required to identify the student and start Parent Portal login.
BEGIN;

CREATE OR REPLACE FUNCTION public.rpc_qr_resolve(p_qr_token text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
DECLARE
  v_row record;
BEGIN
  IF p_qr_token IS NULL OR nullif(trim(p_qr_token), '') IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'missing_token');
  END IF;

  SELECT st.student_id, st.name_en, st.name_local, st.class,
         sc.school_name
    INTO v_row
    FROM public.students st
    JOIN public.schools sc
      ON sc.school_id = st.school_id
     AND lower(btrim(sc.status)) = 'active'
   WHERE st.qr_token = p_qr_token
     AND st.status = 'Active'
   LIMIT 1;

  IF v_row IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_or_inactive');
  END IF;

  -- Do not return photo_url before Parent Portal authentication.
  -- The authenticated dashboard resolves the photo via the signed-URL endpoint.
  RETURN jsonb_build_object(
    'ok', true,
    'student', jsonb_build_object(
      'student_id', v_row.student_id,
      'name_en', v_row.name_en,
      'name_local', v_row.name_local,
      'class', v_row.class,
      'school_name', v_row.school_name
    )
  );
END;
$function$;

COMMIT;
