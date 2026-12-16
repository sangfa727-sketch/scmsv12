-- AI chat context must be isolated to the verified teacher session.
-- Keep rpc_get_chat_messages unchanged because it powers the shared Staff Chat UI.

CREATE OR REPLACE FUNCTION public.rpc_get_ai_chat_context(
  p_session_token text,
  p_limit integer DEFAULT 30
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
  IF NULLIF(trim(p_session_token), '') IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_session');
  END IF;

  SELECT s.school_id, s.teacher_id, s.role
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

  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_session');
  END IF;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'teacher_name', x.teacher_name,
        'text', x.text,
        'created_at', x.created_at
      )
      ORDER BY x.created_at, x.id
    ),
    '[]'::jsonb
  )
    INTO v_rows
    FROM (
      SELECT id, teacher_name, text, created_at
        FROM public.chat_messages
       WHERE school_id = v_sess.school_id
         AND teacher_id = v_sess.teacher_id
         AND channel = 'staff'
       ORDER BY created_at DESC, id DESC
       LIMIT LEAST(GREATEST(COALESCE(p_limit, 30), 1), 50)
    ) AS x;

  RETURN jsonb_build_object('ok', true, 'rows', v_rows);
END;
$function$;

REVOKE ALL ON FUNCTION public.rpc_get_ai_chat_context(text, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.rpc_get_ai_chat_context(text, integer)
  TO anon, authenticated, service_role;
