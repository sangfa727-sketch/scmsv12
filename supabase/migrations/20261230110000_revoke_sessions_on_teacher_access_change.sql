-- Revoke all active web sessions for a teacher whenever their access assignments
-- or per-teacher permission overrides change. Runs in the same transaction as the
-- access mutation, so a failed mutation cannot partially revoke sessions.
BEGIN;

CREATE OR REPLACE FUNCTION private.revoke_teacher_sessions_on_access_change()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF TG_OP = 'DELETE' THEN
    DELETE FROM public.app_web_sessions
     WHERE school_id = OLD.school_id AND teacher_id = OLD.teacher_id;
    RETURN OLD;
  ELSIF TG_OP = 'UPDATE' THEN
    DELETE FROM public.app_web_sessions
     WHERE school_id = OLD.school_id AND teacher_id = OLD.teacher_id;
    IF NEW.school_id IS DISTINCT FROM OLD.school_id
       OR NEW.teacher_id IS DISTINCT FROM OLD.teacher_id THEN
      DELETE FROM public.app_web_sessions
       WHERE school_id = NEW.school_id AND teacher_id = NEW.teacher_id;
    END IF;
    RETURN NEW;
  ELSE
    DELETE FROM public.app_web_sessions
     WHERE school_id = NEW.school_id AND teacher_id = NEW.teacher_id;
    RETURN NEW;
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION private.revoke_teacher_sessions_on_access_change() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_revoke_sessions_teacher_class_assignments ON public.teacher_class_assignments;
CREATE TRIGGER trg_revoke_sessions_teacher_class_assignments
AFTER INSERT OR UPDATE OR DELETE ON public.teacher_class_assignments
FOR EACH ROW EXECUTE FUNCTION private.revoke_teacher_sessions_on_access_change();

DROP TRIGGER IF EXISTS trg_revoke_sessions_teacher_subject_assignments ON public.teacher_subject_assignments;
CREATE TRIGGER trg_revoke_sessions_teacher_subject_assignments
AFTER INSERT OR UPDATE OR DELETE ON public.teacher_subject_assignments
FOR EACH ROW EXECUTE FUNCTION private.revoke_teacher_sessions_on_access_change();

DROP TRIGGER IF EXISTS trg_revoke_sessions_teacher_permissions ON public.teacher_permissions;
CREATE TRIGGER trg_revoke_sessions_teacher_permissions
AFTER INSERT OR UPDATE OR DELETE ON public.teacher_permissions
FOR EACH ROW EXECUTE FUNCTION private.revoke_teacher_sessions_on_access_change();

COMMIT;
