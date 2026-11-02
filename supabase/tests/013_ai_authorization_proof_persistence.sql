-- AI authorization proof persistence contract regression checks.
-- Requires migration 20261102160000_ai_authorization_proof_persistence.sql.
-- Structural checks only; valid-session execution tests are run in isolated E2E.

DO $$
DECLARE
  v_definition text;
  v_count integer;
BEGIN
  IF to_regclass('private.ai_execution_authorization_proofs') IS NULL THEN
    RAISE EXCEPTION 'Authorization proof table is missing';
  END IF;

  IF NOT (SELECT relrowsecurity
            FROM pg_class
           WHERE oid = 'private.ai_execution_authorization_proofs'::regclass) THEN
    RAISE EXCEPTION 'Authorization proof table must have RLS enabled';
  END IF;

  IF has_table_privilege('anon', 'private.ai_execution_authorization_proofs', 'SELECT')
     OR has_table_privilege('authenticated', 'private.ai_execution_authorization_proofs', 'SELECT')
     OR has_table_privilege('service_role', 'private.ai_execution_authorization_proofs', 'SELECT') THEN
    RAISE EXCEPTION 'Browser and service roles must not read authorization proof rows directly';
  END IF;

  SELECT count(*) INTO v_count
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public'
     AND p.proname = 'rpc_ai_execution_authorize'
     AND pg_get_function_identity_arguments(p.oid) =
       'p_session_token text, p_action text, p_rpc text, p_permission_key text, p_class_name text, p_subject_id bigint, p_action_digest text, p_execution_idempotency_key text';
  IF v_count <> 1 THEN
    RAISE EXCEPTION 'Non-confirmation proof-minting authorization overload is missing';
  END IF;

  IF NOT has_function_privilege(
    'anon',
    'public.rpc_ai_execution_authorize(text,text,text,text,text,bigint,text,text)',
    'EXECUTE'
  ) THEN
    RAISE EXCEPTION 'The session-bound authorization overload must remain callable by the n8n anon transport role';
  END IF;

  SELECT pg_get_functiondef(
    'public.rpc_ai_execution_reserve(text,text,uuid,text,text,text)'::regprocedure
  ) INTO v_definition;
  IF v_definition NOT ILIKE '%ai_execution_authorization_proofs%'
     OR v_definition NOT ILIKE '%FOR UPDATE%'
     OR v_definition NOT ILIKE '%authorization_proof_missing_or_invalid%' THEN
    RAISE EXCEPTION 'Reserve must lock and validate a persisted authorization proof';
  END IF;

  SELECT pg_get_functiondef(
    'public.rpc_ai_execution_complete(text,text,jsonb,boolean)'::regprocedure
  ) INTO v_definition;
  IF v_definition NOT ILIKE '%ai_execution_authorization_proofs%'
     OR v_definition NOT ILIKE '%authorization_proof_binding_invalid%'
     OR v_definition NOT ILIKE '%execution_already_failed%' THEN
    RAISE EXCEPTION 'Complete must validate proof binding and preserve terminal failure semantics';
  END IF;

  SELECT pg_get_functiondef(
    'private.capture_ai_confirmation_authorization_proof()'::regprocedure
  ) INTO v_definition;
  IF v_definition NOT ILIKE '%execution_authorized_at%'
     OR v_definition NOT ILIKE '%confirmation_id%'
     OR v_definition NOT ILIKE '%action_digest%'
     OR v_definition NOT ILIKE '%ai_action_execution_registry%' THEN
    RAISE EXCEPTION 'Confirmation authorization trigger must bind the consumed confirmation to the canonical registry';
  END IF;

  IF NOT EXISTS (
    SELECT 1
      FROM pg_trigger
     WHERE tgrelid = 'public.ai_confirmation_pending'::regclass
       AND tgname = 'ai_confirmation_authorization_proof_capture'
       AND NOT tgisinternal
  ) THEN
    RAISE EXCEPTION 'Confirmation authorization proof trigger is missing';
  END IF;

  -- Preserve the existing 7-argument preflight contract; it must not be replaced.
  IF to_regprocedure(
    'public.rpc_ai_execution_authorize(text,text,text,text,text,bigint,boolean)'
  ) IS NULL THEN
    RAISE EXCEPTION 'Existing 7-argument authorization preflight overload must remain available';
  END IF;
END;
$$;
