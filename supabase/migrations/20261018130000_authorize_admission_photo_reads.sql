-- Authorize Admissions photo reads and return only canonical object paths.
-- Public Storage compatibility is intentionally retained until all consumers
-- have moved to short-lived signed URLs and an explicit gated rollout is approved.
BEGIN;

CREATE OR REPLACE FUNCTION public.rpc_authorize_admission_photo_read(
  p_session_token text,
  p_admission_id bigint
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'private', 'pg_temp'
AS $function$
DECLARE
  v_school_id text;
  v_photo_url text;
  v_path text;
  v_new_prefix text;
  v_legacy_prefix text;
BEGIN
  IF nullif(trim(p_session_token), '') IS NULL
     OR p_admission_id IS NULL OR p_admission_id <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_parameters');
  END IF;

  IF private.web_has_permission(
    p_session_token, 'admissions.view', NULL, NULL
  ) IS NOT TRUE THEN
    RETURN jsonb_build_object('ok', false, 'error', 'permission_denied');
  END IF;

  SELECT ws.school_id
    INTO v_school_id
    FROM public.app_web_sessions ws
    JOIN public.teachers t
      ON t.teacher_id = ws.teacher_id
     AND t.school_id = ws.school_id
     AND t.role = ws.role
     AND lower(t.status) = 'active'
    JOIN public.schools sc
      ON sc.school_id = ws.school_id
     AND lower(sc.status) = 'active'
   WHERE ws.session_token = p_session_token
     AND ws.expires_at > now()
   LIMIT 1;

  IF v_school_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_session');
  END IF;

  SELECT a.applicant_photo_url
    INTO v_photo_url
    FROM public.admissions a
   WHERE a.id = p_admission_id
     AND a.school_id = v_school_id
   LIMIT 1;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'admission_not_found');
  END IF;

  v_path := substring(
    v_photo_url FROM '/storage/v1/object/public/student-photos/([^?#]+)'
  );
  v_new_prefix := v_school_id || '/admissions/' || p_admission_id::text || '/';
  v_legacy_prefix := v_school_id || '/admissions/' || p_admission_id::text || '-';

  IF v_path IS NULL
     OR position('..' IN v_path) > 0
     OR position(chr(92) IN v_path) > 0
     OR v_path ~* '%(2e|2f|5c)'
     OR (
       left(v_path, length(v_new_prefix)) = v_new_prefix
       AND (
         substring(v_path FROM length(v_new_prefix) + 1) !~ '^[0-9a-fA-F-]{36}[.](jpg|png|webp)$'
       )
     ) OR (
       left(v_path, length(v_legacy_prefix)) = v_legacy_prefix
       AND substring(v_path FROM length(v_legacy_prefix) + 1) !~ '^[A-Za-z0-9_-]+[.](jpg|png|webp)$'
     ) OR (
       left(v_path, length(v_new_prefix)) <> v_new_prefix
       AND left(v_path, length(v_legacy_prefix)) <> v_legacy_prefix
     ) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'photo_not_available');
  END IF;

  RETURN jsonb_build_object(
    'ok', true,
    'admission_id', p_admission_id::text,
    'school_id', v_school_id,
    'object_path', v_path
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.rpc_authorize_admission_photo_read(text, bigint)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_authorize_admission_photo_read(text, bigint)
  TO service_role;

COMMIT;
