-- SCMS v12 AI authorization proof persistence.
-- Applied to Live Supabase with explicit approval; migration history version is 20261102192509.
-- Proofs are minted only by the confirmed-authorization trigger or the
-- non-confirmation authorization wrapper; reserve/complete require exact binding.

BEGIN;

CREATE TABLE IF NOT EXISTS private.ai_execution_authorization_proofs (
  proof_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  idempotency_key text NOT NULL UNIQUE,
  session_id text NOT NULL,
  school_id text NOT NULL,
  teacher_id text NOT NULL,
  action text NOT NULL,
  resolved_rpc text NOT NULL,
  permission_key text NOT NULL,
  scope_type text NOT NULL CHECK (scope_type IN ('global','class','subject','class_subject')),
  execution_scope jsonb NOT NULL CHECK (jsonb_typeof(execution_scope) = 'object'),
  action_digest text NOT NULL CHECK (action_digest ~ '^[a-f0-9]{64}$'),
  confirmation_id text,
  authorization_source text NOT NULL CHECK (authorization_source IN ('preflight','confirmation')),
  authorized_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz NOT NULL,
  reserved_at timestamptz,
  completed_at timestamptz,
  revoked_at timestamptz,
  CHECK (expires_at > authorized_at),
  CHECK ((authorization_source = 'confirmation') = (confirmation_id IS NOT NULL))
);

CREATE INDEX IF NOT EXISTS ai_execution_authorization_proofs_scope_idx
  ON private.ai_execution_authorization_proofs (school_id, teacher_id, session_id, action);

ALTER TABLE private.ai_execution_authorization_proofs ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.ai_execution_authorization_proofs FROM PUBLIC, anon, authenticated, service_role;

-- Confirmation authorization already locks and atomically claims the consumed
-- confirmation. This trigger persists its proof in the same transaction.
CREATE OR REPLACE FUNCTION private.capture_ai_confirmation_authorization_proof()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_contract record;
  v_scope jsonb;
  v_proof private.ai_execution_authorization_proofs%ROWTYPE;
BEGIN
  IF OLD.execution_authorized_at IS NOT NULL
     OR NEW.execution_authorized_at IS NULL THEN
    RETURN NEW;
  END IF;

  IF nullif(trim(NEW.execution_idempotency_key), '') IS NULL
     OR nullif(trim(NEW.action_digest), '') IS NULL
     OR NEW.action_digest !~ '^[a-fA-F0-9]{64}$'
     OR NEW.cancelled_at IS NOT NULL
     OR NEW.consumed_at IS NULL THEN
    RAISE EXCEPTION 'AI confirmation authorization proof contract invalid';
  END IF;

  SELECT r.permission_key, r.scope_type, r.risk, r.confirmation_required
    INTO v_contract
    FROM private.ai_action_execution_registry r
   WHERE r.action = NEW.action
     AND r.rpc = NEW.resolved_rpc
     AND r.active = true;

  IF NOT FOUND
     OR v_contract.permission_key IS NULL
     OR v_contract.scope_type IS NULL
     OR v_contract.confirmation_required IS NOT TRUE
     OR v_contract.risk IS DISTINCT FROM NEW.risk_class THEN
    RAISE EXCEPTION 'AI confirmation authorization registry binding invalid';
  END IF;

  v_scope := NEW.resolved_args -> '__scms_execution_scope';
  IF jsonb_typeof(v_scope) IS DISTINCT FROM 'object'
     OR NOT (v_scope ? 'class_name')
     OR NOT (v_scope ? 'subject_id') THEN
    RAISE EXCEPTION 'AI confirmation authorization scope missing';
  END IF;

  INSERT INTO private.ai_execution_authorization_proofs (
    idempotency_key, session_id, school_id, teacher_id,
    action, resolved_rpc, permission_key, scope_type, execution_scope,
    action_digest, confirmation_id, authorization_source, expires_at
  ) VALUES (
    NEW.execution_idempotency_key, NEW.session_id, NEW.school_id, NEW.teacher_id,
    NEW.action, NEW.resolved_rpc, v_contract.permission_key, v_contract.scope_type, v_scope,
    lower(NEW.action_digest), NEW.confirmation_id, 'confirmation', now() + interval '5 minutes'
  )
  ON CONFLICT (idempotency_key) DO NOTHING;

  SELECT * INTO v_proof
    FROM private.ai_execution_authorization_proofs
   WHERE idempotency_key = NEW.execution_idempotency_key
   FOR UPDATE;

  IF v_proof.session_id IS DISTINCT FROM NEW.session_id
     OR v_proof.school_id IS DISTINCT FROM NEW.school_id
     OR v_proof.teacher_id IS DISTINCT FROM NEW.teacher_id
     OR v_proof.action IS DISTINCT FROM NEW.action
     OR v_proof.resolved_rpc IS DISTINCT FROM NEW.resolved_rpc
     OR v_proof.action_digest IS DISTINCT FROM lower(NEW.action_digest)
     OR v_proof.confirmation_id IS DISTINCT FROM NEW.confirmation_id
     OR v_proof.authorization_source <> 'confirmation' THEN
    RAISE EXCEPTION 'AI confirmation authorization proof idempotency conflict';
  END IF;

  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS ai_confirmation_authorization_proof_capture
  ON public.ai_confirmation_pending;
CREATE TRIGGER ai_confirmation_authorization_proof_capture
AFTER UPDATE OF execution_authorized_at ON public.ai_confirmation_pending
FOR EACH ROW
WHEN (OLD.execution_authorized_at IS NULL AND NEW.execution_authorized_at IS NOT NULL)
EXECUTE FUNCTION private.capture_ai_confirmation_authorization_proof();

REVOKE ALL ON FUNCTION private.capture_ai_confirmation_authorization_proof() FROM PUBLIC, anon, authenticated;

-- Non-confirmation execution must call this overload (8 arguments). The existing
-- 7-argument RPC remains a read-only preflight and cannot mint a proof.
CREATE OR REPLACE FUNCTION public.rpc_ai_execution_authorize(
  p_session_token text,
  p_action text,
  p_rpc text,
  p_permission_key text,
  p_class_name text,
  p_subject_id bigint,
  p_action_digest text,
  p_execution_idempotency_key text
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private, extensions, pg_temp
AS $function$
DECLARE
  v_authorization jsonb;
  v_proof private.ai_execution_authorization_proofs%ROWTYPE;
  v_scope jsonb;
  v_session_id text;
BEGIN
  IF nullif(trim(p_session_token), '') IS NULL
     OR nullif(trim(p_action), '') IS NULL
     OR nullif(trim(p_rpc), '') IS NULL
     OR nullif(trim(p_permission_key), '') IS NULL
     OR nullif(trim(p_action_digest), '') IS NULL
     OR lower(trim(p_action_digest)) !~ '^[a-f0-9]{64}$'
     OR nullif(trim(p_execution_idempotency_key), '') IS NULL
     OR length(trim(p_execution_idempotency_key)) > 160 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'authorization_proof_contract_invalid');
  END IF;

  v_authorization := public.rpc_ai_execution_authorize(
    p_session_token, p_action, p_rpc, p_permission_key,
    p_class_name, p_subject_id, false
  );

  IF v_authorization ->> 'ok' <> 'true'
     OR v_authorization ->> 'authorized' <> 'true'
     OR v_authorization ->> 'confirmation_required' <> 'false'
     OR v_authorization ->> 'execution_ready' <> 'true' THEN
    RETURN COALESCE(v_authorization, jsonb_build_object('ok', false, 'error', 'authorization_denied'));
  END IF;

  v_session_id := v_authorization ->> 'session_id';
  v_scope := jsonb_build_object(
    'class_name', p_class_name,
    'subject_id', p_subject_id
  );

  INSERT INTO private.ai_execution_authorization_proofs (
    idempotency_key, session_id, school_id, teacher_id,
    action, resolved_rpc, permission_key, scope_type, execution_scope,
    action_digest, confirmation_id, authorization_source, expires_at
  ) VALUES (
    trim(p_execution_idempotency_key), v_session_id,
    v_authorization ->> 'school_id', v_authorization ->> 'teacher_id',
    p_action, p_rpc, p_permission_key, v_authorization ->> 'scope_type', v_scope,
    lower(trim(p_action_digest)), NULL, 'preflight', now() + interval '5 minutes'
  )
  ON CONFLICT (idempotency_key) DO NOTHING;

  SELECT * INTO v_proof
    FROM private.ai_execution_authorization_proofs
   WHERE idempotency_key = trim(p_execution_idempotency_key)
   FOR UPDATE;

  IF v_proof.session_id IS DISTINCT FROM v_session_id
     OR v_proof.school_id IS DISTINCT FROM v_authorization ->> 'school_id'
     OR v_proof.teacher_id IS DISTINCT FROM v_authorization ->> 'teacher_id'
     OR v_proof.action IS DISTINCT FROM p_action
     OR v_proof.resolved_rpc IS DISTINCT FROM p_rpc
     OR v_proof.permission_key IS DISTINCT FROM p_permission_key
     OR v_proof.scope_type IS DISTINCT FROM v_authorization ->> 'scope_type'
     OR v_proof.execution_scope IS DISTINCT FROM v_scope
     OR v_proof.action_digest IS DISTINCT FROM lower(trim(p_action_digest))
     OR v_proof.authorization_source <> 'preflight'
     OR v_proof.revoked_at IS NOT NULL
     OR v_proof.expires_at <= now() THEN
    RETURN jsonb_build_object('ok', false, 'error', 'authorization_proof_conflict');
  END IF;

  RETURN v_authorization || jsonb_build_object(
    'proof_id', v_proof.proof_id,
    'action_digest', v_proof.action_digest,
    'execution_idempotency_key', v_proof.idempotency_key,
    'authorization_proof_expires_at', v_proof.expires_at
  );
EXCEPTION WHEN OTHERS THEN
  RETURN jsonb_build_object('ok', false, 'error', 'authorization_proof_issue_failed');
END;
$function$;

REVOKE ALL ON FUNCTION public.rpc_ai_execution_authorize(text,text,text,text,text,bigint,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.rpc_ai_execution_authorize(text,text,text,text,text,bigint,text,text) TO anon, authenticated;

-- Reservation requires the proof minted by the appropriate authorization path.
CREATE OR REPLACE FUNCTION public.rpc_ai_execution_reserve(
  p_session_token text,
  p_idempotency_key text,
  p_correlation_id uuid,
  p_action text,
  p_resolved_rpc text,
  p_action_digest text
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private, extensions, pg_temp
AS $function$
DECLARE
  v_sess record;
  v_proof private.ai_execution_authorization_proofs%ROWTYPE;
  v_existing private.ai_execution_idempotency%ROWTYPE;
  v_contract record;
  v_subject_id bigint;
  v_session_id text;
BEGIN
  IF nullif(trim(p_session_token), '') IS NULL
     OR nullif(trim(p_idempotency_key), '') IS NULL
     OR p_correlation_id IS NULL
     OR nullif(trim(p_action), '') IS NULL
     OR nullif(trim(p_resolved_rpc), '') IS NULL
     OR nullif(trim(p_action_digest), '') IS NULL
     OR lower(trim(p_action_digest)) !~ '^[a-f0-9]{64}$' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_idempotency_contract');
  END IF;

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

  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_session');
  END IF;

  v_session_id := encode(extensions.digest(p_session_token, 'sha256'), 'hex');

  SELECT * INTO v_proof
    FROM private.ai_execution_authorization_proofs
   WHERE idempotency_key = trim(p_idempotency_key)
   FOR UPDATE;

  IF NOT FOUND
     OR v_proof.session_id IS DISTINCT FROM v_session_id
     OR v_proof.school_id IS DISTINCT FROM v_sess.school_id
     OR v_proof.teacher_id IS DISTINCT FROM v_sess.teacher_id
     OR v_proof.action IS DISTINCT FROM p_action
     OR v_proof.resolved_rpc IS DISTINCT FROM p_resolved_rpc
     OR v_proof.action_digest IS DISTINCT FROM lower(trim(p_action_digest))
     OR v_proof.revoked_at IS NOT NULL
     OR v_proof.expires_at <= now() THEN
    RETURN jsonb_build_object('ok', false, 'error', 'authorization_proof_missing_or_invalid');
  END IF;

  SELECT r.permission_key, r.scope_type
    INTO v_contract
    FROM private.ai_action_execution_registry r
   WHERE r.action = v_proof.action
     AND r.rpc = v_proof.resolved_rpc
     AND r.active = true;

  IF NOT FOUND
     OR v_contract.permission_key IS DISTINCT FROM v_proof.permission_key
     OR v_contract.scope_type IS DISTINCT FROM v_proof.scope_type THEN
    RETURN jsonb_build_object('ok', false, 'error', 'authorization_policy_changed');
  END IF;

  v_subject_id := CASE
    WHEN v_proof.execution_scope -> 'subject_id' IS NULL
      OR v_proof.execution_scope -> 'subject_id' = 'null'::jsonb THEN NULL
    ELSE (v_proof.execution_scope ->> 'subject_id')::bigint
  END;

  IF NOT private.web_has_permission(
    p_session_token,
    v_proof.permission_key,
    nullif(trim(v_proof.execution_scope ->> 'class_name'), ''),
    v_subject_id
  ) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'permission_revoked');
  END IF;

  SELECT * INTO v_existing
    FROM private.ai_execution_idempotency
   WHERE idempotency_key = trim(p_idempotency_key)
   FOR UPDATE;

  IF FOUND THEN
    IF v_existing.session_id IS DISTINCT FROM v_session_id
       OR v_existing.school_id IS DISTINCT FROM v_sess.school_id
       OR v_existing.teacher_id IS DISTINCT FROM v_sess.teacher_id
       OR v_existing.action IS DISTINCT FROM p_action
       OR v_existing.resolved_rpc IS DISTINCT FROM p_resolved_rpc
       OR v_existing.action_digest IS DISTINCT FROM lower(trim(p_action_digest)) THEN
      RETURN jsonb_build_object('ok', false, 'error', 'idempotency_key_conflict');
    END IF;

    IF v_existing.status = 'completed' THEN
      RETURN jsonb_build_object('ok', true, 'reserved', false, 'replayed', true,
        'status', 'completed', 'idempotency_key', v_existing.idempotency_key,
        'correlation_id', v_existing.correlation_id, 'result', v_existing.result);
    ELSIF v_existing.status = 'failed' THEN
      RETURN jsonb_build_object('ok', false, 'reserved', false, 'replayed', true,
        'status', 'failed', 'error', 'execution_already_failed',
        'idempotency_key', v_existing.idempotency_key,
        'correlation_id', v_existing.correlation_id);
    ELSE
      RETURN jsonb_build_object('ok', false, 'reserved', false, 'replayed', true,
        'status', 'reserved', 'error', 'execution_in_progress',
        'idempotency_key', v_existing.idempotency_key,
        'correlation_id', v_existing.correlation_id);
    END IF;
  END IF;

  IF v_proof.reserved_at IS NOT NULL OR v_proof.completed_at IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'authorization_proof_already_used');
  END IF;

  INSERT INTO private.ai_execution_idempotency (
    idempotency_key, correlation_id, session_id, school_id, teacher_id,
    action, resolved_rpc, action_digest, status
  ) VALUES (
    trim(p_idempotency_key), p_correlation_id, v_session_id, v_sess.school_id,
    v_sess.teacher_id, p_action, p_resolved_rpc, lower(trim(p_action_digest)), 'reserved'
  );

  UPDATE private.ai_execution_authorization_proofs
     SET reserved_at = now()
   WHERE proof_id = v_proof.proof_id
     AND reserved_at IS NULL
     AND revoked_at IS NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'AI authorization proof reservation race';
  END IF;

  RETURN jsonb_build_object('ok', true, 'reserved', true, 'replayed', false,
    'status', 'reserved', 'idempotency_key', trim(p_idempotency_key),
    'correlation_id', p_correlation_id);
EXCEPTION
  WHEN unique_violation THEN
    RETURN jsonb_build_object('ok', false, 'error', 'idempotency_race');
  WHEN OTHERS THEN
    RETURN jsonb_build_object('ok', false, 'error', 'idempotency_reserve_failed');
END;
$function$;

-- Completion is bound to the exact reserved proof. Terminal failures never replay
-- as success; a second completion returns the original terminal outcome.
CREATE OR REPLACE FUNCTION public.rpc_ai_execution_complete(
  p_session_token text,
  p_idempotency_key text,
  p_result jsonb,
  p_success boolean
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private, extensions, pg_temp
AS $function$
DECLARE
  v_sess record;
  v_row private.ai_execution_idempotency%ROWTYPE;
  v_proof private.ai_execution_authorization_proofs%ROWTYPE;
  v_session_id text;
  v_status text;
  v_safe_result jsonb;
BEGIN
  IF nullif(trim(p_session_token), '') IS NULL
     OR nullif(trim(p_idempotency_key), '') IS NULL
     OR p_success IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_idempotency_contract');
  END IF;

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

  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_session');
  END IF;

  v_session_id := encode(extensions.digest(p_session_token, 'sha256'), 'hex');

  SELECT * INTO v_row
    FROM private.ai_execution_idempotency
   WHERE idempotency_key = trim(p_idempotency_key)
     AND session_id = v_session_id
     AND school_id = v_sess.school_id
     AND teacher_id = v_sess.teacher_id
   FOR UPDATE;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'idempotency_not_found');
  END IF;

  SELECT * INTO v_proof
    FROM private.ai_execution_authorization_proofs
   WHERE idempotency_key = v_row.idempotency_key
   FOR UPDATE;

  IF NOT FOUND
     OR v_proof.session_id IS DISTINCT FROM v_row.session_id
     OR v_proof.school_id IS DISTINCT FROM v_row.school_id
     OR v_proof.teacher_id IS DISTINCT FROM v_row.teacher_id
     OR v_proof.action IS DISTINCT FROM v_row.action
     OR v_proof.resolved_rpc IS DISTINCT FROM v_row.resolved_rpc
     OR v_proof.action_digest IS DISTINCT FROM v_row.action_digest
     OR v_proof.reserved_at IS NULL
     OR v_proof.revoked_at IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'authorization_proof_binding_invalid');
  END IF;

  IF v_row.status = 'completed' THEN
    RETURN jsonb_build_object('ok', true, 'replayed', true, 'status', 'completed',
      'correlation_id', v_row.correlation_id, 'idempotency_key', v_row.idempotency_key,
      'result', v_row.result);
  ELSIF v_row.status = 'failed' THEN
    RETURN jsonb_build_object('ok', false, 'replayed', true, 'status', 'failed',
      'error', 'execution_already_failed', 'correlation_id', v_row.correlation_id,
      'idempotency_key', v_row.idempotency_key);
  ELSIF v_row.status <> 'reserved' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'execution_state_invalid');
  END IF;

  v_status := CASE WHEN p_success THEN 'completed' ELSE 'failed' END;

  -- p_result is caller-controlled and may contain student/staff PII or business
  -- payloads. Keep only server-derived, non-sensitive execution metadata.
  v_safe_result := jsonb_build_object(
    'outcome', v_status,
    'action', v_row.action,
    'rpc', v_row.resolved_rpc
  );

  UPDATE private.ai_execution_idempotency
     SET status = v_status, result = v_safe_result, completed_at = now()
   WHERE idempotency_key = v_row.idempotency_key;

  UPDATE private.ai_execution_authorization_proofs
     SET completed_at = now()
   WHERE proof_id = v_proof.proof_id
     AND completed_at IS NULL;

  INSERT INTO public.audit_log (
    source, actor, action, school_id, payload, correlation_id, idempotency_key
  ) VALUES (
    'ai', v_sess.teacher_id, 'ai.execution.' || v_status, v_sess.school_id,
    jsonb_build_object(
      'session_id', v_session_id, 'action', v_row.action,
      'resolved_rpc', v_row.resolved_rpc, 'action_digest', v_row.action_digest,
      'status', v_status, 'result', v_safe_result
    ),
    v_row.correlation_id, v_row.idempotency_key
  );

  RETURN jsonb_build_object('ok', p_success, 'replayed', false, 'status', v_status,
    'correlation_id', v_row.correlation_id, 'idempotency_key', v_row.idempotency_key);
EXCEPTION WHEN OTHERS THEN
  RETURN jsonb_build_object('ok', false, 'error', 'idempotency_complete_failed');
END;
$function$;

REVOKE ALL ON FUNCTION public.rpc_ai_execution_reserve(text,text,uuid,text,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.rpc_ai_execution_reserve(text,text,uuid,text,text,text) TO anon, authenticated;
REVOKE ALL ON FUNCTION public.rpc_ai_execution_complete(text,text,jsonb,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.rpc_ai_execution_complete(text,text,jsonb,boolean) TO anon, authenticated;

NOTIFY pgrst, 'reload schema';
COMMIT;
