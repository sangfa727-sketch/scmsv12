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
CREATE TABLE public.payments(id bigserial PRIMARY KEY, invoice_id bigint NOT NULL, amount numeric NOT NULL);
CREATE TABLE public.admissions(id bigserial PRIMARY KEY, registration_invoice_id bigint);
CREATE TABLE public.audit_log(id bigserial PRIMARY KEY, source text, actor text, action text, school_id text, payload jsonb);
-- Use single-quoted SQL body to avoid malformed dollar-quote delimiters.
CREATE FUNCTION public.rpc_delete_invoice(text,bigint) RETURNS jsonb LANGUAGE sql AS 'SELECT ''{}''::jsonb';
REVOKE ALL ON FUNCTION public.rpc_delete_invoice(text,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.rpc_delete_invoice(text,bigint) TO anon,authenticated,service_role;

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

INSERT INTO public.students VALUES
 ('student-a','school-a','Grade 1'),('student-b','school-b','Grade 1');
INSERT INTO public.invoices(school_id,student_id,total_amount,paid_amount,status) VALUES
 ('school-a','student-a',100,0,'Unpaid'),
 ('school-b','student-b',100,0,'Unpaid'),
 ('school-a','student-a',100,100,'Paid'),
 ('school-a','student-a',100,50,'Partial'),
 ('school-a','student-a',100,0,'Unpaid');
INSERT INTO public.payments(invoice_id,amount) VALUES (3,100),(4,50);
INSERT INTO public.admissions(registration_invoice_id) VALUES (5);

\i supabase/migrations/20270102090000_billing_invoice_cancel_workflow.sql

DO $assert$
DECLARE v jsonb;
BEGIN
 v := public.rpc_cancel_invoice('ok',1,'duplicate invoice');
 IF v->>'ok'<>'true' OR (SELECT status FROM invoices WHERE id=1)<>'Cancelled'
    OR (SELECT cancellation_reason FROM invoices WHERE id=1)<>'duplicate invoice'
    OR (SELECT count(*) FROM audit_log WHERE action='billing.invoice.cancel')<>1 THEN
   RAISE EXCEPTION 'valid invoice cancellation failed: %',v;
 END IF;

 v := public.rpc_delete_invoice('ok',1);
 IF v->>'error'<>'invoice_cancellation_required' OR (SELECT status FROM invoices WHERE id=1)<>'Cancelled' THEN
   RAISE EXCEPTION 'legacy physical invoice deletion was not blocked: %',v;
 END IF;

 v := public.rpc_cancel_invoice('ok',1,'second try');
 IF v->>'error'<>'invoice_already_cancelled' THEN RAISE EXCEPTION 'repeat cancellation not rejected: %',v; END IF;
 IF (SELECT count(*) FROM audit_log WHERE action='billing.invoice.cancel')<>1 THEN RAISE EXCEPTION 'repeat cancellation duplicated audit'; END IF;

 v := public.rpc_cancel_invoice('ok',2,'cross school');
 IF v->>'error'<>'not_found' THEN RAISE EXCEPTION 'cross-school invoice exposed: %',v; END IF;

 v := public.rpc_cancel_invoice('no-permission',1,'no permission');
 IF v->>'error'<>'permission_denied' THEN RAISE EXCEPTION 'unauthorized cancellation accepted: %',v; END IF;

 v := public.rpc_cancel_invoice('ok',3,'paid invoice');
 IF v->>'error'<>'invoice_not_cancellable' THEN RAISE EXCEPTION 'paid invoice cancellation accepted: %',v; END IF;

 v := public.rpc_cancel_invoice('ok',4,'partial invoice');
 IF v->>'error'<>'invoice_not_cancellable' THEN RAISE EXCEPTION 'partial invoice cancellation accepted: %',v; END IF;

 v := public.rpc_cancel_invoice('ok',5,'registration invoice');
 IF v->>'error'<>'registration_invoice_linked' THEN RAISE EXCEPTION 'linked registration invoice cancellation accepted: %',v; END IF;

 v := public.rpc_cancel_invoice('ok',1,'   ');
 IF v->>'error'<>'cancellation_reason_required' THEN RAISE EXCEPTION 'blank reason accepted: %',v; END IF;
 v := public.rpc_cancel_invoice('ok',1,repeat('x',501));
 IF v->>'error'<>'cancellation_reason_too_long' THEN RAISE EXCEPTION 'overlong reason accepted: %',v; END IF;

 IF NOT has_function_privilege('anon','public.rpc_delete_invoice(text,bigint)','EXECUTE')
    OR NOT has_function_privilege('authenticated','public.rpc_delete_invoice(text,bigint)','EXECUTE')
    OR NOT has_function_privilege('service_role','public.rpc_delete_invoice(text,bigint)','EXECUTE')
    OR EXISTS (SELECT 1 FROM pg_proc p, LATERAL aclexplode(coalesce(p.proacl, acldefault('f',p.proowner))) a WHERE p.oid='public.rpc_delete_invoice(text,bigint)'::regprocedure AND a.grantee=0 AND a.privilege_type='EXECUTE') THEN
   RAISE EXCEPTION 'legacy delete RPC grants changed';
 END IF;

 IF NOT has_function_privilege('anon','public.rpc_cancel_invoice(text,bigint,text)','EXECUTE')
    OR NOT has_function_privilege('authenticated','public.rpc_cancel_invoice(text,bigint,text)','EXECUTE')
    OR NOT has_function_privilege('service_role','public.rpc_cancel_invoice(text,bigint,text)','EXECUTE')
    OR EXISTS (SELECT 1 FROM pg_proc p, LATERAL aclexplode(coalesce(p.proacl, acldefault('f',p.proowner))) a WHERE p.oid='public.rpc_cancel_invoice(text,bigint,text)'::regprocedure AND a.grantee=0 AND a.privilege_type='EXECUTE') THEN
   RAISE EXCEPTION 'RPC grants are not least-privilege';
 END IF;
END
$assert$;
