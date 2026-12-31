\set ON_ERROR_STOP on

CREATE SCHEMA IF NOT EXISTS private;
DO $roles$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='anon') THEN CREATE ROLE anon NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='authenticated') THEN CREATE ROLE authenticated NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='service_role') THEN CREATE ROLE service_role NOLOGIN; END IF;
END
$roles$;

CREATE TABLE public.students(student_id text PRIMARY KEY, school_id text NOT NULL, class text);
CREATE TABLE public.invoices(
  id bigserial PRIMARY KEY, school_id text NOT NULL, student_id text NOT NULL,
  total_amount numeric NOT NULL, paid_amount numeric NOT NULL DEFAULT 0,
  status text NOT NULL DEFAULT 'Unpaid', updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE public.payments(
  id bigserial PRIMARY KEY, school_id text NOT NULL, invoice_id bigint NOT NULL,
  amount numeric NOT NULL, payment_date date NOT NULL DEFAULT current_date,
  method text NOT NULL DEFAULT 'Cash', received_by text, notes text,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE public.audit_log(
  id bigserial PRIMARY KEY, source text, actor text, action text, school_id text, payload jsonb
);

CREATE FUNCTION public._billing_session(p_token text)
RETURNS TABLE(v_school_id text, v_teacher_id text)
LANGUAGE sql STABLE AS $$
  SELECT CASE WHEN p_token IN ('ok','no-permission') THEN 'school-a' END,
         CASE WHEN p_token IN ('ok','no-permission') THEN 'teacher-a' END
$$;
CREATE FUNCTION private.web_has_permission(p_token text,p_key text,p_class text,p_subject text)
RETURNS boolean LANGUAGE sql STABLE AS $$
  SELECT p_token='ok' AND p_key IN ('billing.write','billing.class.write')
$$;

INSERT INTO public.students VALUES ('student-a','school-a','Grade 1'),('student-b','school-b','Grade 1');
INSERT INTO public.invoices(school_id,student_id,total_amount,status) VALUES
  ('school-a','student-a',100,'Paid'),
  ('school-b','student-b',100,'Paid'),
  ('school-a','student-a',100,'Cancelled');
INSERT INTO public.payments(school_id,invoice_id,amount) VALUES
  ('school-a',1,100), ('school-b',2,100), ('school-a',3,100);

-- Seed existing RPCs and their Production ACLs so CREATE OR REPLACE must retain them.
CREATE FUNCTION public._recalc_invoice(bigint) RETURNS void LANGUAGE sql AS $$ SELECT $$;
REVOKE ALL ON FUNCTION public._recalc_invoice(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public._recalc_invoice(bigint) TO service_role;
CREATE FUNCTION public.rpc_record_payment(text,bigint,numeric,date,text,text) RETURNS jsonb LANGUAGE sql AS $$ SELECT '{}'::jsonb $$;
CREATE FUNCTION public.rpc_delete_payment(text,bigint) RETURNS jsonb LANGUAGE sql AS $$ SELECT '{}'::jsonb $$;
REVOKE ALL ON FUNCTION public.rpc_record_payment(text,bigint,numeric,date,text,text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.rpc_delete_payment(text,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.rpc_record_payment(text,bigint,numeric,date,text,text) TO anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.rpc_delete_payment(text,bigint) TO anon,authenticated,service_role;

CREATE FUNCTION public.rpc_parent_get_dashboard(p_session_token text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_rows jsonb;
BEGIN
  SELECT COALESCE(jsonb_agg(
    jsonb_build_object('payments', COALESCE((
      SELECT jsonb_agg(x.amount)
      FROM (
        SELECT p.id, p.payment_date, p.method, p.amount
          FROM public.payments p
         WHERE p.invoice_id = i.id
         ORDER BY p.payment_date DESC, p.id DESC
      ) x
    ), '[]'::jsonb))
  ), '[]'::jsonb)
  INTO v_rows
  FROM public.invoices i;
  RETURN jsonb_build_object('ok', true, 'invoices', v_rows);
END
$function$;

\i supabase/migrations/20270101000000_billing_payment_void_ledger.sql

DO $assert$
DECLARE
  v jsonb;
  v_count integer;
BEGIN
  IF position('p.status = ''posted''' IN pg_get_functiondef(
    'public.rpc_parent_get_dashboard(text)'::regprocedure
  )) = 0 THEN
    RAISE EXCEPTION 'Parent Portal must exclude voided payments from payment totals';
  END IF;

  PERFORM public._recalc_invoice(1);
  -- Legacy payments are backfilled as posted and a full payment remains paid.
  IF (SELECT status FROM public.payments WHERE id=1) <> 'posted' THEN
    RAISE EXCEPTION 'existing payment not backfilled as posted';
  END IF;
  IF (SELECT paid_amount FROM public.invoices WHERE id=1) <> 100
     OR (SELECT status FROM public.invoices WHERE id=1) <> 'Paid' THEN
    RAISE EXCEPTION 'initial invoice balance not reconciled';
  END IF;

  -- Cancelled is terminal: recalculation must preserve it and new payments are blocked.
  PERFORM public._recalc_invoice(3);
  IF (SELECT status FROM public.invoices WHERE id=3) <> 'Cancelled' THEN
    RAISE EXCEPTION 'recalculation reopened a cancelled invoice';
  END IF;
  v := public.rpc_record_payment('ok',3,10,current_date,'Cash',NULL);
  IF v->>'error' <> 'invoice_cancelled' THEN
    RAISE EXCEPTION 'new payment accepted for cancelled invoice: %',v;
  END IF;
  v := public.rpc_void_payment('ok',3,'payment correction');
  IF v->>'ok' <> 'true'
     OR (SELECT status FROM public.invoices WHERE id=3) <> 'Cancelled'
     OR (SELECT paid_amount FROM public.invoices WHERE id=3) <> 0
     OR (SELECT status FROM public.payments WHERE id=3) <> 'voided' THEN
    RAISE EXCEPTION 'void/recalculation changed cancelled invoice state: %',v;
  END IF;

  -- A nonblank reason is mandatory.
  v := public.rpc_void_payment('ok',1,'  ');
  IF v->>'error' <> 'void_reason_required' THEN RAISE EXCEPTION 'blank reason accepted: %',v; END IF;

  -- No-permission and cross-school callers cannot void.
  v := public.rpc_void_payment('no-permission',1,'duplicate receipt');
  IF v->>'error' <> 'permission_denied' THEN RAISE EXCEPTION 'permission check failed: %',v; END IF;
  v := public.rpc_void_payment('ok',2,'wrong school');
  IF v->>'error' <> 'not_found' THEN RAISE EXCEPTION 'cross-school payment not hidden: %',v; END IF;
  v := public.rpc_void_payment('ok',999,'not mine');
  IF v->>'error' <> 'not_found' THEN RAISE EXCEPTION 'unknown payment not hidden: %',v; END IF;
  v := public.rpc_void_payment('expired',1,'expired session');
  IF v->>'error' <> 'invalid_session' THEN RAISE EXCEPTION 'expired/invalid session accepted: %',v; END IF;

  -- Full payment void retains row, recalculates to unpaid and writes audit.
  v := public.rpc_void_payment('ok',1,'duplicate receipt');
  IF v->>'ok' <> 'true' THEN RAISE EXCEPTION 'void failed: %',v; END IF;
  IF (SELECT status FROM public.payments WHERE id=1) <> 'voided'
     OR (SELECT count(*) FROM public.payments WHERE id=1) <> 1
     OR (SELECT paid_amount FROM public.invoices WHERE id=1) <> 0
     OR (SELECT status FROM public.invoices WHERE id=1) <> 'Unpaid' THEN
    RAISE EXCEPTION 'void did not preserve payment and reset invoice';
  END IF;
  IF (SELECT count(*) FROM public.audit_log WHERE action='billing.payment.void') <> 1 THEN
    RAISE EXCEPTION 'void audit missing';
  END IF;

  -- Repeated void is rejected and cannot duplicate the audit.
  v := public.rpc_void_payment('ok',1,'duplicate receipt');
  IF v->>'error' <> 'payment_already_voided' THEN RAISE EXCEPTION 'repeated void accepted: %',v; END IF;
  IF (SELECT count(*) FROM public.audit_log WHERE action='billing.payment.void') <> 1 THEN
    RAISE EXCEPTION 'repeated void created duplicate audit';
  END IF;

  -- New payment after void is allowed against the restored outstanding balance.
  v := public.rpc_record_payment('ok',1,60,current_date,'Cash',NULL);
  IF v->>'ok' <> 'true' THEN RAISE EXCEPTION 'replacement payment failed: %',v; END IF;
  IF (SELECT paid_amount FROM public.invoices WHERE id=1) <> 60
     OR (SELECT status FROM public.invoices WHERE id=1) <> 'Partial' THEN
    RAISE EXCEPTION 'partial balance incorrect after replacement payment';
  END IF;
  -- Voiding a partial payment also recalculates to Unpaid without deleting it.
  v := public.rpc_void_payment('ok',4,'incorrect amount');
  IF v->>'ok' <> 'true'
     OR (SELECT paid_amount FROM public.invoices WHERE id=1) <> 0
     OR (SELECT status FROM public.invoices WHERE id=1) <> 'Unpaid' THEN
    RAISE EXCEPTION 'partial payment void did not restore unpaid balance: %',v;
  END IF;

  -- Legacy physical-delete RPC is fail-closed.
  v := public.rpc_delete_payment('ok',4);
  IF v->>'error' <> 'payment_void_required' THEN RAISE EXCEPTION 'legacy delete still destructive: %',v; END IF;
  IF (SELECT count(*) FROM public.payments) <> 4 THEN RAISE EXCEPTION 'payment rows were physically deleted'; END IF;

  -- ACL contract: existing RPCs keep their browser grants; new void RPC is granted;
  -- PUBLIC has no execute privilege.
  IF NOT has_function_privilege('anon','public.rpc_void_payment(text,bigint,text)','EXECUTE')
     OR NOT has_function_privilege('authenticated','public.rpc_void_payment(text,bigint,text)','EXECUTE')
     OR NOT has_function_privilege('service_role','public.rpc_void_payment(text,bigint,text)','EXECUTE')
     OR EXISTS (
       SELECT 1 FROM pg_proc p CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
       WHERE p.oid='public.rpc_void_payment(text,bigint,text)'::regprocedure
         AND a.grantee=0 AND a.privilege_type='EXECUTE'
     ) THEN RAISE EXCEPTION 'void RPC ACL incorrect'; END IF;

  IF NOT has_function_privilege('anon','public.rpc_record_payment(text,bigint,numeric,date,text,text)','EXECUTE')
     OR NOT has_function_privilege('authenticated','public.rpc_record_payment(text,bigint,numeric,date,text,text)','EXECUTE')
     OR NOT has_function_privilege('service_role','public.rpc_record_payment(text,bigint,numeric,date,text,text)','EXECUTE')
     OR EXISTS (
       SELECT 1 FROM pg_proc p CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
       WHERE p.oid='public.rpc_record_payment(text,bigint,numeric,date,text,text)'::regprocedure
         AND a.grantee=0 AND a.privilege_type='EXECUTE'
     ) THEN
    RAISE EXCEPTION 'record-payment grants changed';
  END IF;
END
$assert$;

\echo 'PASS: payment void preserves ledger row, recalculates balances, blocks replay/destructive legacy delete, enforces permissions/reason, and preserves RPC grants'
