-- SCMS v12: close unmapped AI actions and bind academic/audit reads to explicit permissions.
-- Unsupported session-lifecycle and parent-session actions remain unavailable to the
-- staff AI gateway until their own identity/permission contracts are implemented.

BEGIN;

INSERT INTO public.permission_definitions
  (permission_key, category, description, scope_type, is_sensitive, is_active)
VALUES
  ('academics.catalog.view', 'academics',
   'View the school academic subject and term catalogs', 'global', false, true),
  ('attendance.audit.view', 'attendance',
   'View school-wide attendance audit history', 'global', true, true)
ON CONFLICT (permission_key) DO UPDATE
SET category = EXCLUDED.category,
    description = EXCLUDED.description,
    scope_type = EXCLUDED.scope_type,
    is_sensitive = EXCLUDED.is_sensitive,
    is_active = EXCLUDED.is_active;

-- A first-login session must not reach the AI control plane before the required
-- password change. Patch the authoritative preflight, confirmed-execution, and
-- canonical-registry entry points. Fail the migration if their identity predicate
-- has drifted rather than silently applying a partial guard.
DO $password_gate$
DECLARE
  v_signature text;
  v_oid regprocedure;
  v_definition text;
  v_matches integer;
  v_signatures text[] := ARRAY[
    'public.rpc_ai_execution_authorize(text,text,text,text,text,bigint,boolean)',
    'public.rpc_ai_execution_authorize(text,text,text,text,text,bigint,boolean,text,text,text)',
    'private.rpc_ai_registry_lookup(text,text)'
  ];
BEGIN
  FOREACH v_signature IN ARRAY v_signatures LOOP
    v_oid := to_regprocedure(v_signature);
    IF v_oid IS NULL THEN
      RAISE EXCEPTION 'Required AI authorization function missing: %', v_signature;
    END IF;

    SELECT pg_get_functiondef(v_oid) INTO v_definition;
    v_matches := regexp_count(v_definition, 't\\.status\\s*=\\s*''active''', 'i');

    IF v_matches = 0 THEN
      IF position('must_change_password' in v_definition) > 0 THEN
        CONTINUE;
      END IF;
      RAISE EXCEPTION 'Active-teacher identity predicate not found in %', v_signature;
    ELSIF v_matches <> 1 THEN
      RAISE EXCEPTION 'Expected one active-teacher predicate in %, found %', v_signature, v_matches;
    END IF;

    v_definition := regexp_replace(
      v_definition,
      't\\.status\\s*=\\s*''active''',
      't.status = ''active'' AND COALESCE(t.must_change_password, false) = false',
      'i'
    );
    EXECUTE v_definition;
  END LOOP;
END;
$password_gate$;

-- Academic catalog visibility follows the existing dashboard visibility role matrix.
INSERT INTO public.role_permissions(role, permission_key, allowed)
SELECT rp.role, 'academics.catalog.view', rp.allowed
FROM public.role_permissions rp
WHERE rp.permission_key = 'dashboard.view'
ON CONFLICT (role, permission_key) DO UPDATE
SET allowed = EXCLUDED.allowed;

-- Attendance audit is a sensitive, school-wide administrative read.
INSERT INTO public.role_permissions(role, permission_key, allowed)
VALUES ('admin', 'attendance.audit.view', true),
       ('super_admin', 'attendance.audit.view', true)
ON CONFLICT (role, permission_key) DO UPDATE
SET allowed = EXCLUDED.allowed;

CREATE OR REPLACE FUNCTION public.rpc_get_subjects(p_session_token text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private, extensions, pg_temp
AS $function$
DECLARE
  v_sess record;
  v_rows jsonb;
BEGIN
  SELECT s.teacher_id, s.school_id, s.role
    INTO v_sess
    FROM public.app_web_sessions s
    JOIN public.teachers t
      ON t.teacher_id = s.teacher_id
     AND t.school_id = s.school_id
     AND t.role = s.role
    JOIN public.schools sc
      ON sc.school_id = s.school_id
     AND sc.status = 'active'
   WHERE s.session_token = p_session_token
     AND s.expires_at > now()
     AND t.status = 'active'
   LIMIT 1;

  IF v_sess IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_session');
  END IF;

  IF NOT private.web_has_permission(p_session_token, 'academics.catalog.view') THEN
    RETURN jsonb_build_object('ok', false, 'error', 'permission_denied');
  END IF;

  SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY x.display_order), '[]'::jsonb)
    INTO v_rows
    FROM (
      SELECT *
        FROM public.subjects
       WHERE school_id = v_sess.school_id
         AND is_active = true
    ) x;

  RETURN jsonb_build_object('ok', true, 'rows', v_rows);
END;
$function$;

CREATE OR REPLACE FUNCTION public.rpc_get_terms(p_session_token text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private, extensions, pg_temp
AS $function$
DECLARE
  v_sess record;
  v_rows jsonb;
BEGIN
  SELECT s.teacher_id, s.school_id, s.role
    INTO v_sess
    FROM public.app_web_sessions s
    JOIN public.teachers t
      ON t.teacher_id = s.teacher_id
     AND t.school_id = s.school_id
     AND t.role = s.role
    JOIN public.schools sc
      ON sc.school_id = s.school_id
     AND sc.status = 'active'
   WHERE s.session_token = p_session_token
     AND s.expires_at > now()
     AND t.status = 'active'
   LIMIT 1;

  IF v_sess IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_session');
  END IF;

  IF NOT private.web_has_permission(p_session_token, 'academics.catalog.view') THEN
    RETURN jsonb_build_object('ok', false, 'error', 'permission_denied');
  END IF;

  SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY x.term_order), '[]'::jsonb)
    INTO v_rows
    FROM (
      SELECT *
        FROM public.terms
       WHERE school_id = v_sess.school_id
    ) x;

  RETURN jsonb_build_object('ok', true, 'rows', v_rows);
END;
$function$;

CREATE OR REPLACE FUNCTION public.rpc_get_attendance_audit(
  p_session_token text,
  p_class text DEFAULT NULL,
  p_from_date date DEFAULT NULL,
  p_to_date date DEFAULT NULL,
  p_limit integer DEFAULT 50
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private, extensions, pg_temp
AS $function$
DECLARE
  v_sess record;
  v_limit integer;
  v_rows jsonb;
BEGIN
  SELECT s.teacher_id, s.school_id, s.role
    INTO v_sess
    FROM public.app_web_sessions s
    JOIN public.teachers t
      ON t.teacher_id = s.teacher_id
     AND t.school_id = s.school_id
     AND t.role = s.role
    JOIN public.schools sc
      ON sc.school_id = s.school_id
     AND sc.status = 'active'
   WHERE s.session_token = p_session_token
     AND s.expires_at > now()
     AND t.status = 'active'
   LIMIT 1;

  IF v_sess IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_session');
  END IF;

  IF v_sess.role NOT IN ('admin', 'super_admin')
     OR NOT private.web_has_permission(p_session_token, 'attendance.audit.view') THEN
    RETURN jsonb_build_object('ok', false, 'error', 'permission_denied');
  END IF;

  IF p_from_date IS NOT NULL AND p_to_date IS NOT NULL
     AND p_from_date > p_to_date THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_date_range');
  END IF;

  v_limit := LEAST(GREATEST(COALESCE(p_limit, 50), 1), 100);

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'id', x.id,
           'ts', x.ts,
           'actor', x.actor,
           'action', x.action,
           'class', x.payload->>'class',
           'date', x.payload->>'date',
           'records_count', COALESCE((x.payload->>'records_count')::integer, 0)
         ) ORDER BY x.ts DESC), '[]'::jsonb)
    INTO v_rows
    FROM (
      SELECT id, ts, actor, action, payload
        FROM public.audit_log
       WHERE school_id = v_sess.school_id
         AND source = 'web'
         AND action = 'attendance.save'
         AND (p_class IS NULL OR payload->>'class' = trim(p_class))
         AND (p_from_date IS NULL OR (payload->>'date')::date >= p_from_date)
         AND (p_to_date IS NULL OR (payload->>'date')::date <= p_to_date)
       ORDER BY ts DESC
       LIMIT v_limit
    ) x;

  RETURN jsonb_build_object('ok', true, 'rows', v_rows,
                            'count', jsonb_array_length(v_rows));
END;
$function$;

-- These actions do not have a safe staff-AI permission/session contract yet:
-- parent actions require parent_sessions; Telegram actions mutate account links;
-- web bootstrap/logout belong to the authentication lifecycle; generic my_data
-- and monthly summary need explicit scope contracts before AI exposure.
DO $registry$
DECLARE
  v_mapped integer;
  v_disabled integer;
BEGIN
  UPDATE private.ai_action_execution_registry
     SET permission_key = 'academics.catalog.view',
         scope_type = 'global'
   WHERE active = true
     AND (action, rpc) IN (
       ('get_subjects', 'rpc_get_subjects'),
       ('get_terms', 'rpc_get_terms')
     );
  GET DIAGNOSTICS v_mapped = ROW_COUNT;
  IF v_mapped <> 2 THEN
    RAISE EXCEPTION 'Expected to map 2 academic catalog actions; mapped %', v_mapped;
  END IF;

  UPDATE private.ai_action_execution_registry
     SET permission_key = CASE
           WHEN action = 'get_health_profile' THEN 'health.view'
           ELSE 'health.edit'
         END,
         scope_type = 'class',
         classification = CASE
           WHEN action = 'get_health_profile' THEN 'sensitive_read'
           ELSE 'health_mutation'
         END
   WHERE active = true
     AND (action, rpc) IN (
       ('add_health_visit', 'rpc_add_health_visit'),
       ('add_vaccination', 'rpc_add_vaccination'),
       ('delete_health_visit', 'rpc_delete_health_visit'),
       ('delete_vaccination', 'rpc_delete_vaccination'),
       ('get_health_profile', 'rpc_get_health_profile'),
       ('upsert_health_profile', 'rpc_upsert_health_profile')
     );
  GET DIAGNOSTICS v_mapped = ROW_COUNT;
  IF v_mapped <> 6 THEN
    RAISE EXCEPTION 'Expected to map 6 Health actions to dedicated class permissions; mapped %', v_mapped;
  END IF;

  UPDATE private.ai_action_execution_registry
     SET permission_key = 'attendance.audit.view',
         scope_type = 'global',
         risk = 'high',
         confirmation_required = true
   WHERE active = true
     AND action = 'get_attendance_audit'
     AND rpc = 'rpc_get_attendance_audit';
  GET DIAGNOSTICS v_mapped = ROW_COUNT;
  IF v_mapped <> 1 THEN
    RAISE EXCEPTION 'Expected to map attendance audit action; mapped %', v_mapped;
  END IF;

  UPDATE private.ai_action_execution_registry
     SET active = false
   WHERE active = true
     AND action IN (
       'get_my_data',
       'get_monthly_summary',
       'parent_get_dashboard',
       'parent_submit_leave_request',
       'telegram_connect_start',
       'telegram_connect_finish',
       'telegram_disconnect',
       'web_bootstrap',
       'web_logout'
     );
  GET DIAGNOSTICS v_disabled = ROW_COUNT;
  IF v_disabled <> 9 THEN
    RAISE EXCEPTION 'Expected to disable 9 unsupported actions; disabled %', v_disabled;
  END IF;
END;
$registry$;

REVOKE ALL ON FUNCTION public.rpc_get_subjects(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.rpc_get_subjects(text) TO anon, authenticated;
REVOKE ALL ON FUNCTION public.rpc_get_terms(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.rpc_get_terms(text) TO anon, authenticated;
REVOKE ALL ON FUNCTION public.rpc_get_attendance_audit(text,text,date,date,integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.rpc_get_attendance_audit(text,text,date,date,integer) TO anon, authenticated;

NOTIFY pgrst, 'reload schema';
COMMIT;
