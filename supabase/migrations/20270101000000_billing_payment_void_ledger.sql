-- Preserve payment history: void instead of physically deleting posted payments.
BEGIN;

ALTER TABLE public.payments
  ADD COLUMN IF NOT EXISTS status text NOT NULL DEFAULT 'posted',
  ADD COLUMN IF NOT EXISTS voided_at timestamptz,
  ADD COLUMN IF NOT EXISTS voided_by text,
  ADD COLUMN IF NOT EXISTS void_reason text;

DO $constraints$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.payments'::regclass
      AND conname = 'payments_status_allowed_check'
  ) THEN
    ALTER TABLE public.payments
      ADD CONSTRAINT payments_status_allowed_check
      CHECK (status IN ('posted', 'voided'));
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.payments'::regclass
      AND conname = 'payments_void_metadata_check'
  ) THEN
    ALTER TABLE public.payments
      ADD CONSTRAINT payments_void_metadata_check
      CHECK (
        (status = 'posted' AND voided_at IS NULL AND voided_by IS NULL AND void_reason IS NULL)
        OR
        (status = 'voided' AND voided_at IS NOT NULL AND voided_by IS NOT NULL
          AND void_reason IS NOT NULL AND length(trim(void_reason)) > 0)
      );
  END IF;
END
$constraints$;

CREATE OR REPLACE FUNCTION public._recalc_invoice(p_invoice_id bigint)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_total numeric;
  v_paid numeric;
BEGIN
  SELECT total_amount INTO v_total
    FROM public.invoices
   WHERE id = p_invoice_id
   FOR UPDATE;

  SELECT COALESCE(SUM(amount), 0) INTO v_paid
    FROM public.payments
   WHERE invoice_id = p_invoice_id
     AND status = 'posted';

  UPDATE public.invoices
     SET paid_amount = v_paid,
         status = CASE
                    -- A cancelled invoice is terminal: payment recalculation may
                    -- update its posted balance but must never reopen it.
                    WHEN status = 'Cancelled' THEN 'Cancelled'
                    WHEN v_paid >= v_total AND v_total > 0 THEN 'Paid'
                    WHEN v_paid > 0 THEN 'Partial'
                    ELSE 'Unpaid'
                  END,
         updated_at = now()
   WHERE id = p_invoice_id;
END
$function$;

CREATE OR REPLACE FUNCTION public.rpc_record_payment(
  p_session_token text,
  p_invoice_id bigint,
  p_amount numeric,
  p_payment_date date,
  p_method text,
  p_notes text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_sess record;
  v_row public.payments%rowtype;
  v_invoice record;
  v_outstanding numeric;
BEGIN
  SELECT * INTO v_sess FROM public._billing_session(p_session_token);
  IF v_sess.v_school_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_session');
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_amount');
  END IF;
  IF p_method IS NULL OR trim(p_method) = '' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'payment_method_required');
  END IF;

  SELECT i.*, s.class INTO v_invoice
    FROM public.invoices i
    JOIN public.students s
      ON s.student_id = i.student_id AND s.school_id = i.school_id
   WHERE i.id = p_invoice_id AND i.school_id = v_sess.v_school_id
   FOR UPDATE;
  IF v_invoice.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'not_found');
  END IF;

  IF NOT private.web_has_permission(p_session_token, 'billing.write', NULL, NULL)
     AND NOT private.web_has_permission(
       p_session_token, 'billing.class.write', nullif(trim(v_invoice.class), '')::text, NULL
     ) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'permission_denied');
  END IF;

  IF v_invoice.status = 'Cancelled' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invoice_cancelled');
  END IF;

  SELECT v_invoice.total_amount - COALESCE(SUM(amount), 0)
    INTO v_outstanding
    FROM public.payments
   WHERE invoice_id = p_invoice_id AND status = 'posted';
  IF p_amount > v_outstanding THEN
    RETURN jsonb_build_object(
      'ok', false, 'error', 'payment_exceeds_balance',
      'outstanding_amount', v_outstanding
    );
  END IF;

  INSERT INTO public.payments(
    school_id, invoice_id, amount, payment_date, method, received_by, notes, status
  )
  VALUES (
    v_sess.v_school_id, p_invoice_id, p_amount, COALESCE(p_payment_date, current_date),
    trim(p_method), v_sess.v_teacher_id, p_notes, 'posted'
  )
  RETURNING * INTO v_row;

  PERFORM public._recalc_invoice(p_invoice_id);

  INSERT INTO public.audit_log(source, actor, action, school_id, payload)
  VALUES (
    'web', v_sess.v_teacher_id, 'billing.payment.create', v_sess.v_school_id,
    jsonb_build_object(
      'payment_id', v_row.id, 'invoice_id', p_invoice_id,
      'amount', p_amount, 'method', trim(p_method)
    )
  );

  RETURN jsonb_build_object('ok', true, 'payment', row_to_json(v_row));
END
$function$;

CREATE OR REPLACE FUNCTION public.rpc_void_payment(
  p_session_token text,
  p_payment_id bigint,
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
  v_row public.payments%rowtype;
  v_reason text;
BEGIN
  SELECT * INTO v_sess FROM public._billing_session(p_session_token);
  IF v_sess.v_school_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_session');
  END IF;

  v_reason := nullif(trim(p_reason), '');
  IF v_reason IS NULL OR length(v_reason) > 500 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'void_reason_required');
  END IF;

  -- Lock the invoice first, matching rpc_record_payment's lock order. This
  -- serializes concurrent payment and void operations for one invoice.
  SELECT i.*, s.class INTO v_invoice
    FROM public.invoices i
    JOIN public.students s
      ON s.student_id = i.student_id AND s.school_id = i.school_id
    JOIN public.payments p ON p.invoice_id = i.id
   WHERE p.id = p_payment_id
     AND i.school_id = v_sess.v_school_id
   FOR UPDATE OF i;
  IF v_invoice.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'not_found');
  END IF;

  IF NOT private.web_has_permission(p_session_token, 'billing.write', NULL, NULL)
     AND NOT private.web_has_permission(
       p_session_token, 'billing.class.write', nullif(trim(v_invoice.class), '')::text, NULL
     ) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'permission_denied');
  END IF;

  SELECT * INTO v_row
    FROM public.payments
   WHERE id = p_payment_id
     AND invoice_id = v_invoice.id
   FOR UPDATE;
  IF v_row.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'not_found');
  END IF;
  IF v_row.status = 'voided' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'payment_already_voided');
  END IF;

  UPDATE public.payments
     SET status = 'voided',
         voided_at = now(),
         voided_by = v_sess.v_teacher_id,
         void_reason = v_reason
   WHERE id = p_payment_id
  RETURNING * INTO v_row;

  PERFORM public._recalc_invoice(v_invoice.id);

  INSERT INTO public.audit_log(source, actor, action, school_id, payload)
  VALUES (
    'web', v_sess.v_teacher_id, 'billing.payment.void', v_sess.v_school_id,
    jsonb_build_object(
      'payment_id', v_row.id, 'invoice_id', v_row.invoice_id,
      'amount', v_row.amount, 'reason', v_reason
    )
  );

  RETURN jsonb_build_object('ok', true, 'payment', row_to_json(v_row));
END
$function$;

-- Keep the old RPC callable for compatibility, but fail closed: no legacy
-- client can physically erase a financial payment record.
CREATE OR REPLACE FUNCTION public.rpc_delete_payment(
  p_session_token text,
  p_payment_id bigint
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
    JOIN public.payments p ON p.invoice_id = i.id
    JOIN public.students s
      ON s.student_id = i.student_id AND s.school_id = i.school_id
   WHERE p.id = p_payment_id AND i.school_id = v_sess.v_school_id;
  IF v_invoice.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'not_found');
  END IF;

  IF NOT private.web_has_permission(p_session_token, 'billing.write', NULL, NULL)
     AND NOT private.web_has_permission(
       p_session_token, 'billing.class.write', nullif(trim(v_invoice.class), '')::text, NULL
     ) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'permission_denied');
  END IF;

  RETURN jsonb_build_object('ok', false, 'error', 'payment_void_required');
END
$function$;

REVOKE ALL ON FUNCTION public.rpc_void_payment(text, bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.rpc_void_payment(text, bigint, text)
  TO anon, authenticated, service_role;

-- Parent Portal must not present voided entries as successful payments.
-- Keep the voided row in staff history, but expose only posted collections to parents.
DO $parent_portal$
DECLARE
  v_definition text;
  v_anchor constant text := 'WHERE p.invoice_id = i.id';
  v_at integer;
BEGIN
  SELECT pg_get_functiondef(
    'public.rpc_parent_get_dashboard(text)'::regprocedure
  ) INTO v_definition;

  v_at := strpos(v_definition, v_anchor);
  IF v_at = 0 OR strpos(substr(v_definition, v_at + length(v_anchor)), v_anchor) > 0 THEN
    RAISE EXCEPTION 'Expected one Parent Portal payment query anchor; refusing unsafe rewrite';
  END IF;

  v_definition := replace(
    v_definition,
    v_anchor,
    v_anchor || ' AND p.status = ''posted'''
  );
  EXECUTE v_definition;
END
$parent_portal$;

COMMIT;
