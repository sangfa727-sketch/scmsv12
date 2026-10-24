-- Forward-only reconciliation for Live session identity hardening.
-- Re-applies the intended billing helper contract and installs teacher identity
-- revocation triggers. Only sessions whose stored identity is stale are expired.
-- No teacher, student, billing, or other business records are changed.

BEGIN;

CREATE SCHEMA IF NOT EXISTS private;

CREATE OR REPLACE FUNCTION public._billing_session(p_session_token text)
RETURNS TABLE(v_school_id text, v_teacher_id text)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
BEGIN
  RETURN QUERY
    SELECT s.school_id, s.teacher_id
      FROM public.app_web_sessions AS s
      JOIN public.teachers AS t
        ON t.teacher_id = s.teacher_id
       AND t.school_id = s.school_id
       AND t.role = s.role
     WHERE s.session_token = p_session_token
       AND s.expires_at > now()
       AND t.status = 'active';
END;
$function$;

CREATE OR REPLACE FUNCTION public._billing_admin_session(p_session_token text)
RETURNS TABLE(v_school_id text, v_teacher_id text)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
BEGIN
  RETURN QUERY
    SELECT s.school_id, s.teacher_id
      FROM public.app_web_sessions AS s
      JOIN public.teachers AS t
        ON t.teacher_id = s.teacher_id
       AND t.school_id = s.school_id
       AND t.role = s.role
     WHERE s.session_token = p_session_token
       AND s.expires_at > now()
       AND t.status = 'active'
       AND t.role IN ('admin', 'super_admin');
END;
$function$;

REVOKE ALL ON FUNCTION public._billing_session(text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._billing_admin_session(text) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION private.revoke_web_sessions_on_teacher_identity_change()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
BEGIN
  IF TG_OP = 'DELETE' THEN
    UPDATE public.app_web_sessions
       SET expires_at = LEAST(expires_at, now()),
           last_seen_at = now()
     WHERE teacher_id = OLD.teacher_id
       AND expires_at > now();
    RETURN OLD;
  END IF;

  IF OLD.school_id IS DISTINCT FROM NEW.school_id
     OR OLD.role IS DISTINCT FROM NEW.role
     OR OLD.status IS DISTINCT FROM NEW.status THEN
    UPDATE public.app_web_sessions
       SET expires_at = LEAST(expires_at, now()),
           last_seen_at = now()
     WHERE teacher_id = OLD.teacher_id
       AND expires_at > now();
  END IF;

  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION private.revoke_web_sessions_on_teacher_identity_change() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS teachers_revoke_web_sessions_on_identity_change ON public.teachers;
DROP TRIGGER IF EXISTS teachers_revoke_web_sessions_on_delete ON public.teachers;

CREATE TRIGGER teachers_revoke_web_sessions_on_identity_change
AFTER UPDATE OF school_id, role, status ON public.teachers
FOR EACH ROW
EXECUTE FUNCTION private.revoke_web_sessions_on_teacher_identity_change();

CREATE TRIGGER teachers_revoke_web_sessions_on_delete
AFTER DELETE ON public.teachers
FOR EACH ROW
EXECUTE FUNCTION private.revoke_web_sessions_on_teacher_identity_change();

-- Expire only currently active sessions that no longer match a live, active
-- teacher's school and role. Do not select or return session tokens.
UPDATE public.app_web_sessions AS s
   SET expires_at = LEAST(s.expires_at, now()),
       last_seen_at = now()
 WHERE s.expires_at > now()
   AND NOT EXISTS (
     SELECT 1
       FROM public.teachers AS t
      WHERE t.teacher_id = s.teacher_id
        AND t.school_id = s.school_id
        AND t.role = s.role
        AND t.status = 'active'
   );

COMMIT;
