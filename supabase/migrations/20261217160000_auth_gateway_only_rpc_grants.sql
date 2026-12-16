-- Password-based teacher authentication is routed through the rate-limited
-- teacher-auth Edge Function. Browser roles must not bypass that gateway by
-- invoking the underlying credential RPCs through PostgREST.
--
-- Keep the existing Edge Function path working: it calls these RPCs with the
-- service_role credential after IP + identity rate limits have passed.

REVOKE ALL ON FUNCTION public.rpc_teacher_login(text, text, text)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.rpc_teacher_login_by_login_name(text, text, text)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.rpc_email_login(text, text, text)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.rpc_email_signup(text, text, text, text, text, text)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.rpc_teacher_card_login_start(text)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.rpc_teacher_web_login(text, text, text)
  FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION public.rpc_teacher_login(text, text, text)
  TO service_role;
GRANT EXECUTE ON FUNCTION public.rpc_teacher_login_by_login_name(text, text, text)
  TO service_role;
GRANT EXECUTE ON FUNCTION public.rpc_email_login(text, text, text)
  TO service_role;
GRANT EXECUTE ON FUNCTION public.rpc_email_signup(text, text, text, text, text, text)
  TO service_role;
GRANT EXECUTE ON FUNCTION public.rpc_teacher_card_login_start(text)
  TO service_role;
GRANT EXECUTE ON FUNCTION public.rpc_teacher_web_login(text, text, text)
  TO service_role;
