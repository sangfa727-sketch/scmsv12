-- SCMS v12: revoke web sessions when a school becomes inactive.
-- This is a server-side lifecycle guard: every session-backed RPC becomes
-- fail-closed after suspension because its canonical session row is expired.
-- New sessions (including login RPCs) cannot be issued for inactive schools.
-- Also expose the registry's active flag required by the n8n canonical gate.

BEGIN;

CREATE OR REPLACE FUNCTION private.guard_app_web_session_school_active()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private, pg_temp
AS $function$
DECLARE
  v_school_status text;
BEGIN
  -- FOR SHARE serializes session creation/renewal against a concurrent
  -- schools.status update. If the session wins first, the school update's
  -- AFTER trigger expires it; if suspension wins first, this rejects it.
  SELECT s.status
    INTO v_school_status
    FROM public.schools s
   WHERE s.school_id = NEW.school_id
   FOR SHARE;

  IF v_school_status IS DISTINCT FROM 'active' THEN
    -- Permit revocation/expiry updates for sessions belonging to a school
    -- that has just been suspended; never permit those sessions to be extended.
    IF TG_OP = 'UPDATE' AND NEW.expires_at <= now() THEN
      RETURN NEW;
    END IF;

    RAISE EXCEPTION USING
      ERRCODE = '28000',
      MESSAGE = 'school_inactive';
  END IF;

  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_guard_app_web_sessions_school_active
  ON public.app_web_sessions;

CREATE TRIGGER trg_guard_app_web_sessions_school_active
BEFORE INSERT OR UPDATE ON public.app_web_sessions
FOR EACH ROW
EXECUTE FUNCTION private.guard_app_web_session_school_active();


CREATE OR REPLACE FUNCTION private.revoke_school_sessions_on_deactivation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private, pg_temp
AS $function$
BEGIN
  IF OLD.status IS DISTINCT FROM NEW.status
     AND NEW.status IS DISTINCT FROM 'active' THEN

    UPDATE public.app_web_sessions
       SET expires_at = LEAST(expires_at, now()),
           last_seen_at = now()
     WHERE school_id = NEW.school_id
       AND expires_at > now();

    UPDATE public.ai_confirmation_pending
       SET cancelled_at = now()
     WHERE school_id = NEW.school_id
       AND consumed_at IS NULL
       AND cancelled_at IS NULL;
  END IF;

  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_revoke_school_sessions_on_deactivation
  ON public.schools;

CREATE TRIGGER trg_revoke_school_sessions_on_deactivation
AFTER UPDATE OF status ON public.schools
FOR EACH ROW
EXECUTE FUNCTION private.revoke_school_sessions_on_deactivation();


-- Repair pre-existing inactive-school sessions at migration time. This also
-- makes the guard safe when a school was suspended before this migration landed.
UPDATE public.app_web_sessions s
   SET expires_at = LEAST(s.expires_at, now()),
       last_seen_at = now()
  FROM public.schools sc
 WHERE sc.school_id = s.school_id
   AND sc.status IS DISTINCT FROM 'active'
   AND s.expires_at > now();

UPDATE public.ai_confirmation_pending c
   SET cancelled_at = now()
  FROM public.schools sc
 WHERE sc.school_id = c.school_id
   AND sc.status IS DISTINCT FROM 'active'
   AND c.consumed_at IS NULL
   AND c.cancelled_at IS NULL;


-- The n8n canonical registry gate requires an explicit active=true field.
-- Only active registry rows are returned, and the boolean is now part of the
-- stable RPC contract instead of being inferred by the workflow.
CREATE OR REPLACE FUNCTION private.rpc_ai_registry_lookup(
  p_session_token text,
  p_action text
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private, extensions, pg_temp
AS $function$
DECLARE
  v_session public.app_web_sessions%rowtype;
  v_teacher public.teachers%rowtype;
  v_registry private.ai_action_execution_registry%rowtype;
BEGIN
  SELECT *
    INTO v_session
    FROM public.app_web_sessions
   WHERE session_token = p_session_token
     AND expires_at > now()
   LIMIT 1;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok',false,'error','auth_required');
  END IF;

  SELECT t.*
    INTO v_teacher
    FROM public.teachers t
    JOIN public.schools sc
      ON sc.school_id = t.school_id
     AND sc.status = 'active'
   WHERE t.teacher_id = v_session.teacher_id
     AND t.school_id = v_session.school_id
     AND t.role = v_session.role
     AND t.status = 'active'
   LIMIT 1;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok',false,'error','teacher_session_invalid');
  END IF;

  SELECT *
    INTO v_registry
    FROM private.ai_action_execution_registry
   WHERE action = p_action
     AND active = true
   LIMIT 1;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok',false,'error','action_not_registered');
  END IF;

  RETURN jsonb_build_object(
    'ok',true,
    'action',v_registry.action,
    'rpc',v_registry.rpc,
    'risk',v_registry.risk,
    'confirmation_required',v_registry.confirmation_required,
    'permission_key',v_registry.permission_key,
    'scope_type',v_registry.scope_type,
    'classification',v_registry.classification,
    'active',v_registry.active
  );
EXCEPTION
  WHEN OTHERS THEN
    RETURN jsonb_build_object('ok',false,'error','registry_lookup_failed');
END;
$function$;

REVOKE ALL ON FUNCTION private.guard_app_web_session_school_active() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.revoke_school_sessions_on_deactivation() FROM PUBLIC, anon, authenticated;

NOTIFY pgrst, 'reload schema';

COMMIT;
