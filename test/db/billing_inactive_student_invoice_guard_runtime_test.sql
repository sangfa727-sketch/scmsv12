\set ON_ERROR_STOP on

-- Isolated runtime regression for inactive-student invoice creation.
CREATE SCHEMA IF NOT EXISTS private;

DO $roles$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
    CREATE ROLE anon NOLOGIN;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
    CREATE ROLE authenticated NOLOGIN;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN
    CREATE ROLE service_role NOLOGIN;
  END IF;
END
$roles$;

CREATE TABLE public.students (
  student_id text PRIMARY KEY,
  school_id text NOT NULL,
  class text,
  status text NOT NULL
);
CREATE TABLE public.terms (id bigint PRIMARY KEY, school_id text NOT NULL);
CREATE TABLE public.fee_items (id bigint PRIMARY KEY, school_id text NOT NULL);
CREATE TABLE public.invoices (
  id bigserial PRIMARY KEY,
  school_id text NOT NULL,
  student_id text NOT NULL,
  term_id bigint,
  due_date date,
  notes text,
  total_amount numeric NOT NULL,
  created_by text,
  invoice_number text,
  paid_amount numeric NOT NULL DEFAULT 0,
  status text NOT NULL DEFAULT 'Unpaid'
);
CREATE TABLE public.invoice_items (
  id bigserial PRIMARY KEY,
  invoice_id bigint NOT NULL,
  fee_item_id bigint,
  description text NOT NULL,
  amount numeric NOT NULL
);
CREATE TABLE public.audit_log (
  id bigserial PRIMARY KEY,
  source text,
  actor text,
  action text,
  school_id text,
  payload jsonb
);

CREATE FUNCTION public._billing_session(p_token text)
RETURNS TABLE(v_school_id text, v_teacher_id text)
LANGUAGE sql STABLE AS $$
  SELECT 'school_a'::text, 'teacher_a'::text WHERE p_token = 'valid-token'
$$;

CREATE FUNCTION private.web_has_permission(
  p_token text, p_key text, p_class text, p_subject text
) RETURNS boolean LANGUAGE sql STABLE AS $$
  SELECT p_token = 'valid-token' AND p_key IN ('billing.write', 'billing.class.write')
$$;

INSERT INTO public.students(student_id, school_id, class, status) VALUES
  ('student-active', 'school_a', 'Grade 1', 'Active'),
  ('student-pending', 'school_a', 'Grade 1', 'Pending'),
  ('student-inactive', 'school_a', 'Grade 1', 'Inactive'),
  ('student-other-school', 'school_b', 'Grade 1', 'Active');
INSERT INTO public.terms(id, school_id) VALUES (1, 'school_a');
INSERT INTO public.fee_items(id, school_id) VALUES (1, 'school_a');

-- Seed the existing Production RPC ACL before CREATE OR REPLACE. The
-- migration must preserve this allowlist and must not re-enable PUBLIC.
CREATE FUNCTION public.rpc_create_invoice(
  p_session_token text, p_student_id text, p_term_id bigint,
  p_due_date date, p_notes text, p_items jsonb
) RETURNS jsonb LANGUAGE sql AS $$ SELECT '{}'::jsonb $$;
REVOKE ALL ON FUNCTION public.rpc_create_invoice(text,text,bigint,date,text,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.rpc_create_invoice(text,text,bigint,date,text,jsonb)
  TO anon, authenticated, service_role;

\i supabase/migrations/20261231230000_billing_inactive_student_invoice_guard.sql

DO $assert$
DECLARE
  v_result jsonb;
  v_count integer;
BEGIN
  v_result := public.rpc_create_invoice(
    'valid-token', 'student-inactive', 1, current_date + 30, NULL,
    '[{"description":"Tuition","amount":"100"}]'::jsonb
  );
  IF v_result->>'ok' <> 'false' OR v_result->>'error' <> 'student_not_active' THEN
    RAISE EXCEPTION 'inactive student invoice should be rejected: %', v_result;
  END IF;
  SELECT count(*) INTO v_count FROM public.invoices;
  IF v_count <> 0 THEN
    RAISE EXCEPTION 'rejected inactive invoice unexpectedly persisted';
  END IF;

  v_result := public.rpc_create_invoice(
    'valid-token', 'student-pending', 1, current_date + 30, 'Registration',
    '[{"description":"Registration fee","amount":"100"}]'::jsonb
  );
  IF v_result->>'ok' <> 'true' THEN
    RAISE EXCEPTION 'Pending student registration invoice must remain allowed: %', v_result;
  END IF;

  v_result := public.rpc_create_invoice(
    'valid-token', 'student-active', 1, current_date + 30, NULL,
    '[{"description":"Tuition","amount":"250"}]'::jsonb
  );
  IF v_result->>'ok' <> 'true' THEN
    RAISE EXCEPTION 'active student invoice should succeed: %', v_result;
  END IF;

  v_result := public.rpc_create_invoice(
    'valid-token', 'student-other-school', 1, current_date + 30, NULL,
    '[{"description":"Tuition","amount":"100"}]'::jsonb
  );
  IF v_result->>'ok' <> 'false' OR v_result->>'error' <> 'student_not_found' THEN
    RAISE EXCEPTION 'cross-school student must be rejected: %', v_result;
  END IF;

  IF (SELECT count(*) FROM public.invoices) <> 2
     OR (SELECT count(*) FROM public.invoice_items) <> 2
     OR (SELECT count(*) FROM public.audit_log WHERE action = 'billing.invoice.create') <> 2 THEN
    RAISE EXCEPTION 'successful invoice persistence/audit counts are inconsistent';
  END IF;

  IF has_function_privilege('anon', 'public.rpc_create_invoice(text,text,bigint,date,text,jsonb)', 'EXECUTE')
     IS DISTINCT FROM true
     OR has_function_privilege('authenticated', 'public.rpc_create_invoice(text,text,bigint,date,text,jsonb)', 'EXECUTE')
     IS DISTINCT FROM true
     OR has_function_privilege('service_role', 'public.rpc_create_invoice(text,text,bigint,date,text,jsonb)', 'EXECUTE')
     IS DISTINCT FROM true
     OR EXISTS (
       SELECT 1
         FROM pg_proc p
         CROSS JOIN LATERAL aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
        WHERE p.oid = 'public.rpc_create_invoice(text,text,bigint,date,text,jsonb)'::regprocedure
          AND a.grantee = 0
          AND a.privilege_type = 'EXECUTE'
     ) THEN
    RAISE EXCEPTION 'RPC execute allowlist was not preserved or PUBLIC was enabled';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p
    WHERE p.oid = 'public.rpc_create_invoice(text,text,bigint,date,text,jsonb)'::regprocedure
      AND p.prosecdef
      AND p.proconfig @> ARRAY['search_path=public, pg_temp']
  ) THEN
    RAISE EXCEPTION 'RPC SECURITY DEFINER/search_path contract changed';
  END IF;
END
$assert$;

\echo 'PASS: inactive invoice blocked; Pending registration and Active billing preserved; tenant isolation, invoice items, audit and browser grants verified'
