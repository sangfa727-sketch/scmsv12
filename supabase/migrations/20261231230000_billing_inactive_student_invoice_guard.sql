-- Prevent creating new invoices for archived students while preserving
-- Pending-student registration billing and all historical invoice reads.
CREATE OR REPLACE FUNCTION public.rpc_create_invoice(
  p_session_token text,
  p_student_id text,
  p_term_id bigint,
  p_due_date date,
  p_notes text,
  p_items jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_sess record;
  v_student record;
  v_invoice public.invoices%rowtype;
  v_item jsonb;
  v_total numeric := 0;
  v_amount numeric;
  v_description text;
BEGIN
  SELECT * INTO v_sess FROM public._billing_session(p_session_token);
  IF v_sess.v_school_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_session');
  END IF;

  SELECT s.student_id, s.class, s.status
    INTO v_student
    FROM public.students s
   WHERE s.student_id = p_student_id
     AND s.school_id = v_sess.v_school_id
   LIMIT 1
   FOR UPDATE;

  IF v_student IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'student_not_found');
  END IF;

  IF NOT private.web_has_permission(p_session_token, 'billing.write', NULL, NULL)
     AND NOT private.web_has_permission(
       p_session_token, 'billing.class.write',
       nullif(trim(v_student.class), '')::text, NULL
     ) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'permission_denied');
  END IF;

  -- Inactive is archived: preserve old invoices, but block new financial
  -- obligations until the student is reactivated. Check permission first so
  -- callers without billing access cannot infer a student's archive state.
  -- Pending is intentionally allowed for Admissions registration billing.
  IF lower(trim(coalesce(v_student.status, ''))) = 'inactive' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'student_not_active');
  END IF;

  IF p_student_id IS NULL OR trim(p_student_id) = '' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'student_required');
  END IF;

  IF p_term_id IS NOT NULL
     AND NOT EXISTS (
       SELECT 1 FROM public.terms t
        WHERE t.id = p_term_id AND t.school_id = v_sess.v_school_id
     ) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'term_not_found');
  END IF;

  IF p_items IS NULL OR jsonb_typeof(p_items) <> 'array'
     OR jsonb_array_length(p_items) = 0 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'no_items',
                              'message', 'Add at least one line item');
  END IF;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
    IF jsonb_typeof(v_item) <> 'object' THEN
      RETURN jsonb_build_object('ok', false, 'error', 'invalid_line_item');
    END IF;
    v_description := nullif(trim(v_item->>'description'), '');
    IF v_description IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'error', 'description_required');
    END IF;
    IF nullif(v_item->>'amount', '') IS NULL
       OR (v_item->>'amount') !~ '^([0-9]+)(\.[0-9]+)?$' THEN
      RETURN jsonb_build_object('ok', false, 'error', 'invalid_amount');
    END IF;
    v_amount := (v_item->>'amount')::numeric;
    IF v_amount < 0 THEN
      RETURN jsonb_build_object('ok', false, 'error', 'invalid_amount');
    END IF;
    IF nullif(v_item->>'fee_item_id', '') IS NOT NULL
       AND NOT EXISTS (
         SELECT 1 FROM public.fee_items f
          WHERE f.id = (v_item->>'fee_item_id')::bigint
            AND f.school_id = v_sess.v_school_id
       ) THEN
      RETURN jsonb_build_object('ok', false, 'error', 'fee_item_not_found');
    END IF;
    v_total := v_total + v_amount;
  END LOOP;

  IF v_total <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invoice_total_must_be_positive');
  END IF;

  INSERT INTO public.invoices(
    school_id, student_id, term_id, due_date, notes, total_amount, created_by
  )
  VALUES (
    v_sess.v_school_id, p_student_id, p_term_id, p_due_date, p_notes,
    v_total, v_sess.v_teacher_id
  )
  RETURNING * INTO v_invoice;

  UPDATE public.invoices
     SET invoice_number = 'INV-' || lpad(v_invoice.id::text, 5, '0')
   WHERE id = v_invoice.id
  RETURNING * INTO v_invoice;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
    INSERT INTO public.invoice_items(invoice_id, fee_item_id, description, amount)
    VALUES (
      v_invoice.id,
      nullif(v_item->>'fee_item_id', '')::bigint,
      trim(v_item->>'description'),
      (v_item->>'amount')::numeric
    );
  END LOOP;

  INSERT INTO public.audit_log(source, actor, action, school_id, payload)
  VALUES (
    'web', v_sess.v_teacher_id, 'billing.invoice.create', v_sess.v_school_id,
    jsonb_build_object(
      'invoice_id', v_invoice.id,
      'student_id', p_student_id,
      'total_amount', v_invoice.total_amount,
      'term_id', p_term_id
    )
  );

  RETURN jsonb_build_object('ok', true, 'invoice', row_to_json(v_invoice));
END;
$function$;
