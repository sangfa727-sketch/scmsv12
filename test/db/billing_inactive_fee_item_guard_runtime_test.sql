\set ON_ERROR_STOP on
CREATE ROLE anon;
CREATE ROLE authenticated;
CREATE ROLE service_role;

CREATE SCHEMA private;
CREATE TABLE public.students(student_id text PRIMARY KEY,school_id text NOT NULL,class text,status text NOT NULL DEFAULT 'Active');
CREATE TABLE public.terms(id bigint PRIMARY KEY,school_id text NOT NULL);
CREATE TABLE public.fee_items(id bigint PRIMARY KEY,school_id text NOT NULL,is_active boolean NOT NULL);
CREATE TABLE public.invoices(id bigserial PRIMARY KEY,school_id text,student_id text,term_id bigint,due_date date,notes text,total_amount numeric,paid_amount numeric DEFAULT 0,status text DEFAULT 'Unpaid',created_by text,invoice_number text,updated_at timestamptz DEFAULT now());
CREATE TABLE public.invoice_items(id bigserial PRIMARY KEY,invoice_id bigint,fee_item_id bigint,description text,amount numeric);
CREATE TABLE public.audit_log(id bigserial PRIMARY KEY,source text,actor text,action text,school_id text,payload jsonb);

CREATE FUNCTION public._billing_session(p_token text)
RETURNS TABLE(v_school_id text,v_teacher_id text)
LANGUAGE sql STABLE AS $$
 SELECT CASE WHEN p_token='ok' THEN 'school-a' END,
        CASE WHEN p_token='ok' THEN 'teacher-a' END
$$;
CREATE FUNCTION private.web_has_permission(p_token text,p_key text,p_class text,p_subject text)
RETURNS boolean LANGUAGE sql STABLE AS $$
 SELECT p_token='ok' AND p_key='billing.class.write'
$$;

-- Existing signature/ACL are seeded to prove CREATE OR REPLACE retains grants.
CREATE FUNCTION public.rpc_create_invoice(text,text,bigint,date,text,jsonb)
RETURNS jsonb LANGUAGE sql AS 'SELECT ''{}''::jsonb';
REVOKE ALL ON FUNCTION public.rpc_create_invoice(text,text,bigint,date,text,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.rpc_create_invoice(text,text,bigint,date,text,jsonb)
 TO anon,authenticated,service_role;

INSERT INTO students(student_id,school_id,class,status) VALUES
 ('stu-a','school-a','Grade 1','Active'),
 ('stu-pending','school-a','Grade 1','Pending'),
 ('stu-inactive','school-a','Grade 1','Inactive'),
 ('stu-b','school-b','Grade 1','Active');
INSERT INTO fee_items VALUES(1,'school-a',true),(2,'school-a',false),(3,'school-b',true);

\i supabase/migrations/20270101120000_billing_inactive_fee_item_guard.sql

DO $assert$
DECLARE v jsonb;
BEGIN
 v:=rpc_create_invoice('ok','stu-a',NULL,NULL,NULL,
   '[{"fee_item_id":1,"description":"Active fee","amount":"100"}]'::jsonb);
 IF v->>'ok'<>'true' OR (SELECT count(*) FROM invoice_items)<>1 THEN
   RAISE EXCEPTION 'active fee item invoice failed: %',v;
 END IF;

 v:=rpc_create_invoice('ok','stu-a',NULL,NULL,NULL,
   '[{"fee_item_id":2,"description":"Inactive fee","amount":"100"}]'::jsonb);
 IF v->>'error'<>'fee_item_not_available' OR (SELECT count(*) FROM invoices)<>1 THEN
   RAISE EXCEPTION 'inactive fee item was accepted: %',v;
 END IF;

 v:=rpc_create_invoice('ok','stu-a',NULL,NULL,NULL,
   '[{"fee_item_id":3,"description":"Other school fee","amount":"100"}]'::jsonb);
 IF v->>'error'<>'fee_item_not_available' OR (SELECT count(*) FROM invoices)<>1 THEN
   RAISE EXCEPTION 'cross-school fee item was accepted: %',v;
 END IF;

 -- Inactive students cannot receive new invoices; Pending registration billing remains valid.
 v:=rpc_create_invoice('ok','stu-inactive',NULL,NULL,NULL,
   '[{"fee_item_id":1,"description":"Archived student fee","amount":"100"}]'::jsonb);
 IF v->>'error'<>'student_not_active' OR (SELECT count(*) FROM invoices)<>1 THEN
   RAISE EXCEPTION 'inactive student invoice was accepted: %',v;
 END IF;

 v:=rpc_create_invoice('ok','stu-pending',NULL,NULL,NULL,
   '[{"fee_item_id":1,"description":"Registration fee","amount":"250"}]'::jsonb);
 IF v->>'ok'<>'true' OR (SELECT count(*) FROM invoices)<>2 THEN
   RAISE EXCEPTION 'Pending registration invoice failed: %',v;
 END IF;

 -- Manual line items remain supported by the existing workflow.
 v:=rpc_create_invoice('ok','stu-a',NULL,NULL,NULL,
   '[{"description":"Manual approved charge","amount":"50"}]'::jsonb);
 IF v->>'ok'<>'true' OR (SELECT count(*) FROM invoices)<>3 THEN
   RAISE EXCEPTION 'manual invoice line regressed: %',v;
 END IF;

 IF NOT has_function_privilege('anon','public.rpc_create_invoice(text,text,bigint,date,text,jsonb)','EXECUTE')
 OR NOT has_function_privilege('authenticated','public.rpc_create_invoice(text,text,bigint,date,text,jsonb)','EXECUTE')
 OR NOT has_function_privilege('service_role','public.rpc_create_invoice(text,text,bigint,date,text,jsonb)','EXECUTE')
 OR EXISTS(SELECT 1 FROM pg_proc p,LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
   WHERE p.oid='public.rpc_create_invoice(text,text,bigint,date,text,jsonb)'::regprocedure
   AND a.grantee=0 AND a.privilege_type='EXECUTE') THEN
   RAISE EXCEPTION 'RPC ACL changed';
 END IF;
END
$assert$;
