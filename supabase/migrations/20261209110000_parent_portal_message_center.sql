-- Parent Portal Message Center: persistent per-parent read state and session-bound RPCs.
-- This migration is additive. It does not modify existing parent messages or sessions.
BEGIN;

CREATE TABLE IF NOT EXISTS public.parent_message_reads (
  school_id text NOT NULL REFERENCES public.schools(school_id) ON DELETE CASCADE,
  parent_email text NOT NULL CHECK (
    parent_email = lower(btrim(parent_email))
    AND char_length(parent_email) BETWEEN 3 AND 254
  ),
  message_id bigint NOT NULL REFERENCES public.parent_comms(id) ON DELETE CASCADE,
  read_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (school_id, parent_email, message_id)
);

ALTER TABLE public.parent_message_reads ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.parent_message_reads FROM PUBLIC, anon, authenticated;
GRANT ALL ON TABLE public.parent_message_reads TO service_role;

CREATE INDEX IF NOT EXISTS idx_parent_comms_parent_student_created
  ON public.parent_comms (school_id, student_id, date DESC, created_at DESC, id DESC);

CREATE INDEX IF NOT EXISTS idx_parent_comms_parent_class_created
  ON public.parent_comms (school_id, class, date DESC, created_at DESC, id DESC)
  WHERE student_id IS NULL;

CREATE OR REPLACE FUNCTION public.rpc_parent_get_messages(
  p_session_token text,
  p_limit integer DEFAULT 50,
  p_before_created_at timestamptz DEFAULT NULL,
  p_before_id bigint DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
DECLARE
  v_sess record;
  v_limit integer;
  v_rows jsonb := '[]'::jsonb;
  v_unread_count bigint := 0;
  v_has_more boolean := false;
BEGIN
  IF p_session_token IS NULL OR btrim(p_session_token) = ''
     OR ((p_before_created_at IS NULL) <> (p_before_id IS NULL)) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_request');
  END IF;

  SELECT ps.session_token, ps.student_id, ps.school_id,
         lower(btrim(ps.parent_email)) AS parent_email, st.class
    INTO v_sess
    FROM public.parent_sessions ps
    JOIN public.students st
      ON st.student_id = ps.student_id
     AND st.school_id = ps.school_id
     AND st.status = 'Active'
     AND lower(btrim(st.parent_email)) = lower(btrim(ps.parent_email))
    JOIN public.schools sc
      ON sc.school_id = ps.school_id
     AND sc.status = 'active'
   WHERE ps.session_token = p_session_token
     AND ps.expires_at > now();

  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_session');
  END IF;

  UPDATE public.parent_sessions
     SET last_seen_at = now()
   WHERE session_token = p_session_token;

  v_limit := greatest(1, least(COALESCE(p_limit, 50), 100));

  SELECT count(*)
    INTO v_unread_count
    FROM public.parent_comms pc
   WHERE pc.school_id = v_sess.school_id
     AND (
       pc.student_id = v_sess.student_id
       OR (
         pc.student_id IS NULL
         AND (pc.class IS NULL OR pc.class = v_sess.class)
       )
     )
     AND COALESCE(pc.status, '') <> 'Failed'
     AND NOT EXISTS (
       SELECT 1
         FROM public.parent_message_reads r
        WHERE r.school_id = v_sess.school_id
          AND r.parent_email = v_sess.parent_email
          AND r.message_id = pc.id
     );

  SELECT COALESCE(
           jsonb_agg(
             jsonb_build_object(
               'id', page.id,
               'date', page.date,
               'type', page.type,
               'message_preview', page.message_preview,
               'created_at', page.sort_at,
               'is_read', page.is_read
             )
             ORDER BY page.sort_at DESC, page.id DESC
           ),
           '[]'::jsonb
         )
    INTO v_rows
    FROM (
      SELECT pc.id, pc.date, pc.type, pc.message_preview,
             COALESCE(pc.created_at, pc."timestamp", pc.date::timestamptz, '-infinity'::timestamptz) AS sort_at,
             EXISTS (
               SELECT 1
                 FROM public.parent_message_reads r
                WHERE r.school_id = v_sess.school_id
                  AND r.parent_email = v_sess.parent_email
                  AND r.message_id = pc.id
             ) AS is_read
        FROM public.parent_comms pc
       WHERE pc.school_id = v_sess.school_id
         AND (
           pc.student_id = v_sess.student_id
           OR (
             pc.student_id IS NULL
             AND (pc.class IS NULL OR pc.class = v_sess.class)
           )
         )
         AND COALESCE(pc.status, '') <> 'Failed'
         AND (
           p_before_created_at IS NULL
           OR (
             COALESCE(pc.created_at, pc."timestamp", pc.date::timestamptz, '-infinity'::timestamptz),
             pc.id
           ) < (p_before_created_at, p_before_id)
         )
       ORDER BY sort_at DESC, pc.id DESC
       LIMIT v_limit + 1
    ) page;

  v_has_more := jsonb_array_length(v_rows) > v_limit;
  IF v_has_more THEN
    SELECT COALESCE(jsonb_agg(entry.value ORDER BY entry.ordinality), '[]'::jsonb)
      INTO v_rows
      FROM jsonb_array_elements(v_rows) WITH ORDINALITY AS entry(value, ordinality)
     WHERE entry.ordinality <= v_limit;
  END IF;

  RETURN jsonb_build_object(
    'ok', true,
    'rows', v_rows,
    'unread_count', v_unread_count,
    'has_more', v_has_more
  );
END
$function$;

CREATE OR REPLACE FUNCTION public.rpc_parent_mark_message_read(
  p_session_token text,
  p_message_id bigint
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
DECLARE
  v_sess record;
  v_read_at timestamptz;
  v_unread_count bigint := 0;
BEGIN
  IF p_session_token IS NULL OR btrim(p_session_token) = '' OR p_message_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_request');
  END IF;

  SELECT ps.session_token, ps.student_id, ps.school_id,
         lower(btrim(ps.parent_email)) AS parent_email, st.class
    INTO v_sess
    FROM public.parent_sessions ps
    JOIN public.students st
      ON st.student_id = ps.student_id
     AND st.school_id = ps.school_id
     AND st.status = 'Active'
     AND lower(btrim(st.parent_email)) = lower(btrim(ps.parent_email))
    JOIN public.schools sc
      ON sc.school_id = ps.school_id
     AND sc.status = 'active'
   WHERE ps.session_token = p_session_token
     AND ps.expires_at > now();

  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_session');
  END IF;

  IF NOT EXISTS (
    SELECT 1
      FROM public.parent_comms pc
     WHERE pc.id = p_message_id
       AND pc.school_id = v_sess.school_id
       AND (
         pc.student_id = v_sess.student_id
         OR (
           pc.student_id IS NULL
           AND (pc.class IS NULL OR pc.class = v_sess.class)
         )
       )
       AND COALESCE(pc.status, '') <> 'Failed'
  ) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'message_not_found');
  END IF;

  INSERT INTO public.parent_message_reads (school_id, parent_email, message_id)
  VALUES (v_sess.school_id, v_sess.parent_email, p_message_id)
  ON CONFLICT (school_id, parent_email, message_id) DO NOTHING;

  SELECT read_at
    INTO v_read_at
    FROM public.parent_message_reads
   WHERE school_id = v_sess.school_id
     AND parent_email = v_sess.parent_email
     AND message_id = p_message_id;

  UPDATE public.parent_sessions
     SET last_seen_at = now()
   WHERE session_token = p_session_token;

  SELECT count(*)
    INTO v_unread_count
    FROM public.parent_comms pc
   WHERE pc.school_id = v_sess.school_id
     AND (
       pc.student_id = v_sess.student_id
       OR (
         pc.student_id IS NULL
         AND (pc.class IS NULL OR pc.class = v_sess.class)
       )
     )
     AND COALESCE(pc.status, '') <> 'Failed'
     AND NOT EXISTS (
       SELECT 1
         FROM public.parent_message_reads r
        WHERE r.school_id = v_sess.school_id
          AND r.parent_email = v_sess.parent_email
          AND r.message_id = pc.id
     );

  RETURN jsonb_build_object('ok', true, 'read_at', v_read_at, 'unread_count', v_unread_count);
END
$function$;

REVOKE EXECUTE ON FUNCTION public.rpc_parent_get_messages(text, integer, timestamptz, bigint)
  FROM PUBLIC, authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_parent_get_messages(text, integer, timestamptz, bigint)
  TO anon, service_role;

REVOKE EXECUTE ON FUNCTION public.rpc_parent_mark_message_read(text, bigint)
  FROM PUBLIC, authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_parent_mark_message_read(text, bigint)
  TO anon, service_role;

COMMIT;
