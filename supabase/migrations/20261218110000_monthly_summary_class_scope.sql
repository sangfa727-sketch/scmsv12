-- Enforce class-scoped visibility for Monthly Summary rows.
-- The session is tenant-bound; each returned class must independently pass report_card.view.
CREATE OR REPLACE FUNCTION public.rpc_get_monthly_summary(
  p_session_token text,
  p_year_month text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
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
   WHERE s.session_token = p_session_token
     AND s.expires_at > now()
     AND t.status = 'active'
     AND COALESCE(t.must_change_password, false) = false
   LIMIT 1;

  IF v_sess.teacher_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_session');
  END IF;

  SELECT COALESCE(
           jsonb_agg(to_jsonb(x) ORDER BY x.class, x.name_en),
           '[]'::jsonb
         )
    INTO v_rows
    FROM public.monthly_summary x
   WHERE x.school_id = v_sess.school_id
     AND x.year_month = COALESCE(p_year_month, to_char(current_date, 'YYYY-MM'))
     AND private.web_has_permission(
           p_session_token,
           'report_card.view',
           x.class,
           NULL
         );

  RETURN jsonb_build_object('ok', true, 'rows', v_rows);
END;
$function$;
