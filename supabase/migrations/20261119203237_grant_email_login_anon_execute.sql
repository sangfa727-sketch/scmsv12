-- Restore the intended public email/password sign-in RPC path.
-- The landing-page email sign-in request uses the Supabase anon key.
-- Keep the grant narrowly scoped: do not grant PUBLIC or authenticated.
GRANT EXECUTE ON FUNCTION public.rpc_email_login(text, text, text) TO anon;
