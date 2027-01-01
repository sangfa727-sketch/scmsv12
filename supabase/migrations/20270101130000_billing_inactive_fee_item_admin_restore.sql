-- Admin-only visibility for inactive Fee Catalog records.
-- Existing active-only catalog RPC remains unchanged for invoice creators.
BEGIN;

CREATE OR REPLACE FUNCTION public.rpc_get_inactive_fee_items(p_session_token text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_sess record;
BEGIN
  SELECT * INTO v_sess
    FROM public._billing_admin_session(p_session_token);
  IF v_sess.v_school_id IS NULL THEN
    RETURN jsonb_build_object('ok',false,'error','permission_denied');
  END IF;

  RETURN jsonb_build_object(
    'ok',true,
    'rows',coalesce((
      SELECT jsonb_agg(to_jsonb(f) ORDER BY f.category,f.name)
        FROM public.fee_items f
       WHERE f.school_id=v_sess.v_school_id
         AND f.is_active=false
    ),'[]'::jsonb)
  );
END
$function$;

REVOKE ALL ON FUNCTION public.rpc_get_inactive_fee_items(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.rpc_get_inactive_fee_items(text)
  TO anon, authenticated, service_role;

COMMIT;
