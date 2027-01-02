-- Invoice cancellation is a reversible-workflow replacement for physical deletion.
-- Only unpaid invoices without any payment history and not linked to an Admission
-- registration invoice may be cancelled. Existing school fee policy is unchanged.
BEGIN;

ALTER TABLE public.invoices
  ADD COLUMN IF NOT EXISTS cancelled_at timestamptz,
  ADD COLUMN IF NOT EXISTS cancelled_by text,
  ADD COLUMN IF NOT EXISTS cancellation_reason text;

CREATE OR REPLACE FUNCTION public.rpc_cancel_invoice(
  p_session_token text,
  p_id bigint,
  p_reason text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_sess record;
  v_invoice record;
  v_reason text := nullif(trim(coalesce(p_reason, '')), '');
BEGIN
  SELECT * INTO v_sess FROM public._billing_session(p_session_token);
  IF v_sess.v_school_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_session');
  END IF;
  IF v_reason IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'cancellation_reason_required');
  END IF;
  IF length(v_reason) > 500 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'cancellation_reason_too_long');
  END IF;

  SELECT i.*, s.class
    INTO v_invoice
    FROM public.invoices i
    JOIN public.students s
      ON s.student_id = i.student_id AND s.school_id = i.school_id
   WHERE i.id = p_id AND i.school_id = v_sess.v_school_id
   FOR UPDATE OF i;

  IF v_invoice.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'not_found');
  END IF;

  IF NOT private.web_has_permission(p_session_token, 'billing.write', NULL, NULL)
     AND NOT private.web_has_permission(
       p_session_token, 'billing.class.write', nullif(trim(v_invoice.class), ''), NULL
     ) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'permission_denied');
  END IF;

  IF v_invoice.status = 'Cancelled' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invoice_already_cancelled');
  END IF;

  -- Preserve the existing registration-invoice relationship. A separate,
  -- explicitly designed Admissions workflow must handle unlink/reissue.
  IF to_regclass('public.admissions') IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.admissions a
     WHERE a.registration_invoice_id = p_id
  ) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'registration_invoice_linked');
  END IF;

  -- Do not cancel invoices with any payment history, including voided rows.
  IF EXISTS (SELECT 1 FROM public.payments p WHERE p.invoice_id = p_id)
     OR coalesce(v_invoice.paid_amount, 0) <> 0
     OR v_invoice.status NOT IN ('Unpaid', 'Overdue') THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invoice_not_cancellable');
  END IF;

  UPDATE public.invoices
     SET status = 'Cancelled',
         cancelled_at = now(),
         cancelled_by = v_sess.v_teacher_id,
         cancellation_reason = v_reason,
         updated_at = now()
   WHERE id = p_id AND school_id = v_sess.v_school_id;

  INSERT INTO public.audit_log(source, actor, action, school_id, payload)
  VALUES (
    'web', v_sess.v_teacher_id, 'billing.invoice.cancel', v_sess.v_school_id,
    jsonb_build_object(
      'invoice_id', v_invoice.id,
      'student_id', v_invoice.student_id,
      'total_amount', v_invoice.total_amount,
      'reason', v_reason
    )
  );

  RETURN jsonb_build_object('ok', true, 'invoice_id', p_id, 'status', 'Cancelled');
END
$function$;

REVOKE ALL ON FUNCTION public.rpc_cancel_invoice(text, bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.rpc_cancel_invoice(text, bigint, text)
  TO anon, authenticated, service_role;


-- Retire physical invoice deletion while retaining the existing RPC contract.
CREATE OR REPLACE FUNCTION public.rpc_delete_invoice(
  p_session_token text,
  p_id bigint
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_sess record;
  v_invoice record;
BEGIN
  SELECT * INTO v_sess FROM public._billing_session(p_session_token);
  IF v_sess.v_school_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_session');
  END IF;

  SELECT i.*, s.class INTO v_invoice
    FROM public.invoices i
    JOIN public.students s ON s.student_id=i.student_id AND s.school_id=i.school_id
   WHERE i.id=p_id AND i.school_id=v_sess.v_school_id;
  IF v_invoice.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'not_found');
  END IF;

  IF NOT private.web_has_permission(p_session_token, 'billing.write', NULL, NULL)
     AND NOT private.web_has_permission(
       p_session_token, 'billing.class.write', nullif(trim(v_invoice.class), ''), NULL
     ) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'permission_denied');
  END IF;

  RETURN jsonb_build_object(
    'ok', false,
    'error', 'invoice_cancellation_required',
    'message', 'Invoices are retained for audit history. Use the cancellation workflow instead.'
  );
END
$function$;

COMMIT;
