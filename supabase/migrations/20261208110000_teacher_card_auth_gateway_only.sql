-- Teacher ID card authentication must be callable only by the trusted Edge Function.
-- The browser now uses teacher-auth for both challenge creation and PIN verification.
REVOKE EXECUTE ON FUNCTION public.rpc_teacher_card_login_start(text)
  FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.rpc_teacher_web_login(text, text, text)
  FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION public.rpc_teacher_card_login_start(text)
  TO service_role;
GRANT EXECUTE ON FUNCTION public.rpc_teacher_web_login(text, text, text)
  TO service_role;
