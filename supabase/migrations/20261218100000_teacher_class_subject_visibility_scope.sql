-- Restrict teacher bootstrap class names and subject catalog rows to active assignments.
-- Administrative roles retain school-wide visibility. Unknown roles fail closed.
-- Guarded replacements avoid silently patching an unexpected live function definition.

DO $migration$
DECLARE
  v_def text;
  v_old text;
  v_new text;
BEGIN
  SELECT pg_get_functiondef(p.oid)
    INTO v_def
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public'
     AND p.proname = 'rpc_web_bootstrap'
     AND p.proargtypes = '25'::oidvector
   LIMIT 1;

  IF v_def IS NULL THEN
    RAISE EXCEPTION 'rpc_web_bootstrap(text) not found';
  END IF;

  v_old := $old$
   where s.school_id = v_sess.school_id
     and s.status = 'Active';
$old$;

  v_new := $new$
   where s.school_id = v_sess.school_id
     and s.status = 'Active'
     and (
       v_sess.role in ('admin', 'super_admin', 'school_coordinator', 'administrative_assistant')
       or (
         v_sess.role in ('teacher', 'senior_teacher', 'assistant_teacher')
         and exists (
           select 1
             from public.teacher_class_assignments a
            where a.school_id = v_sess.school_id
              and a.teacher_id = v_sess.teacher_id
              and a.class_name = trim(s.class)
              and a.is_active = true
         )
       )
     );
$new$;

  IF position(v_new IN v_def) = 0 THEN
    IF position(v_old IN v_def) = 0 THEN
      RAISE EXCEPTION 'rpc_web_bootstrap class visibility marker not found; refusing unsafe rewrite';
    END IF;
    v_def := replace(v_def, v_old, v_new);
    EXECUTE v_def;
  END IF;
END
$migration$;

DO $migration$
DECLARE
  v_def text;
  v_old text;
  v_new text;
BEGIN
  SELECT pg_get_functiondef(p.oid)
    INTO v_def
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public'
     AND p.proname = 'rpc_get_subjects'
     AND p.proargtypes = '25'::oidvector
   LIMIT 1;

  IF v_def IS NULL THEN
    RAISE EXCEPTION 'rpc_get_subjects(text) not found';
  END IF;

  v_old := $old$
        FROM public.subjects
       WHERE school_id = v_sess.school_id
         AND is_active = true
$old$;

  v_new := $new$
        FROM public.subjects AS subject_row
       WHERE subject_row.school_id = v_sess.school_id
         AND subject_row.is_active = true
         AND (
           v_sess.role in ('admin', 'super_admin', 'school_coordinator', 'administrative_assistant')
           OR (
             v_sess.role in ('teacher', 'senior_teacher', 'assistant_teacher')
             AND EXISTS (
               SELECT 1
                 FROM public.teacher_subject_assignments a
                WHERE a.school_id = v_sess.school_id
                  AND a.teacher_id = v_sess.teacher_id
                  AND a.subject_id = subject_row.id
                  AND a.is_active = true
             )
           )
         )
$new$;

  IF position(v_new IN v_def) = 0 THEN
    IF position(v_old IN v_def) = 0 THEN
      RAISE EXCEPTION 'rpc_get_subjects visibility marker not found; refusing unsafe rewrite';
    END IF;
    v_def := replace(v_def, v_old, v_new);
    EXECUTE v_def;
  END IF;
END
$migration$;
