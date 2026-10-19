-- Revoke the server-side parent session on explicit Parent Portal sign-out.
-- The browser must not be the only place where a bearer session is invalidated.

BEGIN;

CREATE OR REPLACE FUNCTION public.rpc_parent_logout(p_session_token text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
BEGIN
  IF p_session_token IS NULL OR nullif(trim(p_session_token), '') IS NULL THEN
    RETURN jsonb_build_object('ok', true);
  END IF;

  -- Idempotent and non-enumerating: unknown/already-revoked tokens also succeed.
  DELETE FROM public.parent_sessions
   WHERE session_token = p_session_token;

  RETURN jsonb_build_object('ok', true);
END
$function$;

REVOKE ALL ON FUNCTION public.rpc_parent_logout(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.rpc_parent_logout(text) TO anon, authenticated;

COMMIT;
