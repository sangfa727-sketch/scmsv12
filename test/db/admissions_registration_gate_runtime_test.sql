\set ON_ERROR_STOP on
BEGIN;
CREATE SCHEMA IF NOT EXISTS private;
CREATE SCHEMA IF NOT EXISTS extensions;
DO $roles$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='anon') THEN CREATE ROLE anon; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='authenticated') THEN CREATE ROLE authenticated; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='service_role') THEN CREATE ROLE service_role; END IF;
END
$roles$;

CREATE TABLE public.teachers(
  teacher_id text PRIMARY KEY, school_id text NOT NULL, role text NOT NULL,
  status text NOT NULL, must_change_password boolean NOT NULL DEFAULT false
);
CREATE TABLE public.app_web_sessions(
  session_token text PRIMARY KEY, teacher_id text NOT NULL, school_id text NOT NULL,
  role text NOT NULL, expires_at timestamptz NOT NULL
);
CREATE TABLE public.students(
  student_id text PRIMARY KEY, school_id text NOT NULL, name_local text, name_mm text,
  name_en text, class text, grade text, gender text, date_of_birth date, dob date,
  home_color text, house_color text, house text, parent_name text, parent_phone text,
  parent_phone2 text, parent_email text, status text NOT NULL, enrollment_date date,
  photo_url text, qr_token text
);
CREATE TABLE public.invoices(
  id bigint PRIMARY KEY, school_id text NOT NULL, student_id text NOT NULL,
  status text NOT NULL, total_amount numeric NOT NULL, paid_amount numeric NOT NULL DEFAULT 0,
  notes text, invoice_type text NOT NULL DEFAULT 'general'
);
CREATE TABLE public.admissions(
  id bigint PRIMARY KEY, school_id text NOT NULL, status text NOT NULL,
  applicant_name_en text NOT NULL, applicant_name_local text, gender text,
  date_of_birth date, desired_class text, parent_name text, parent_phone text,
  parent_email text, applicant_photo_url text, converted_student_id text,
  registration_invoice_id bigint
);
CREATE TABLE public.audit_log(
  id bigserial PRIMARY KEY, source text, actor text, action text,
  school_id text, payload jsonb
);
CREATE OR REPLACE FUNCTION extensions.gen_random_bytes(p_count integer)
RETURNS bytea LANGUAGE sql IMMUTABLE AS $$
  SELECT decode(repeat('ab', p_count), 'hex')
$$;

CREATE OR REPLACE FUNCTION private.web_has_permission(
  p_token text, p_key text, p_class text, p_subject bigint
) RETURNS boolean LANGUAGE sql STABLE AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.app_web_sessions s
    JOIN public.teachers t ON t.teacher_id=s.teacher_id
      AND t.school_id=s.school_id AND t.role=s.role
    WHERE s.session_token=p_token AND s.expires_at>now()
      AND t.status='active' AND NOT t.must_change_password
  )
$$;
CREATE OR REPLACE FUNCTION private.web_has_student_permission(
  p_token text, p_key text, p_student_id text
) RETURNS boolean LANGUAGE sql STABLE AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.app_web_sessions s
    JOIN public.teachers t ON t.teacher_id=s.teacher_id
      AND t.school_id=s.school_id AND t.role=s.role
    WHERE s.session_token=p_token AND s.expires_at>now()
      AND t.status='active' AND NOT t.must_change_password
  )
$$;

INSERT INTO teachers VALUES
 ('ADMIN-A','S-A','admin','active',false),
 ('ASSIST-A','S-A','administrative_assistant','active',false),
 ('ADMIN-B','S-B','admin','active',false);
INSERT INTO app_web_sessions VALUES
 ('admin-token','ADMIN-A','S-A','admin',now()+interval '1 day'),
 ('assist-token','ASSIST-A','S-A','administrative_assistant',now()+interval '1 day'),
 ('other-school-token','ADMIN-B','S-B','admin',now()+interval '1 day');
INSERT INTO admissions(id,school_id,status,applicant_name_en,desired_class)
VALUES (1,'S-A','Accepted','Applicant One','Grade 1'),
       (2,'S-A','Applied','Applicant Two','Grade 1'),
       (3,'S-A','Enrolled','Legacy Applicant','Grade 1');
INSERT INTO students(student_id,school_id,name_en,class,status)
VALUES ('STU-OTHER','S-A','Other Student','Grade 1','Pending'),
       ('STU-ASSIST','S-A','Assistant Student','Grade 1','Pending'),
       ('STU-LEGACY','S-A','Legacy Student','Grade 1','Active');
INSERT INTO invoices(id,school_id,student_id,status,total_amount,paid_amount,notes)
VALUES (10,'S-A','STU-OTHER','Paid',100,100,'Registration'),
       (11,'S-A','STU-ASSIST','Paid',100,100,'Registration'),
       (12,'S-A','STU-OTHER','Unpaid',100,0,'Tuition'),
       (13,'S-A','STU-LEGACY','Paid',150,150,'Registration fee');
UPDATE admissions SET converted_student_id='STU-LEGACY',registration_invoice_id=13 WHERE id=3;

\ir ../../supabase/migrations/20261230210000_harden_admissions_registration_gate.sql

DO $admissions_test$
DECLARE v jsonb; v_student text;
BEGIN
  IF NOT EXISTS(SELECT 1 FROM invoices WHERE id=13 AND invoice_type='registration') THEN
    RAISE EXCEPTION 'valid legacy linked Registration Invoice must be backfilled to typed registration';
  END IF;

  -- Client cannot choose Active: server always creates Pending.
  SELECT public.rpc_convert_admission_to_student('admin-token',1,'Grade 1',NULL,'Active') INTO v;
  IF v->>'ok'<>'true' OR v#>>'{student,status}'<>'Pending' THEN
    RAISE EXCEPTION 'conversion must force Pending status: %',v;
  END IF;
  v_student := v#>>'{student,student_id}';
  IF NOT EXISTS(SELECT 1 FROM students WHERE student_id=v_student AND status='Pending') THEN
    RAISE EXCEPTION 'converted student must persist as Pending';
  END IF;
  SELECT public.rpc_convert_admission_to_student('admin-token',1,NULL,NULL,'Pending') INTO v;
  IF v->>'error'<>'already_converted' THEN
    RAISE EXCEPTION 'duplicate conversion must be rejected: %',v;
  END IF;
  SELECT public.rpc_convert_admission_to_student('admin-token',2,NULL,NULL,'Pending') INTO v;
  IF v->>'error'<>'admission_not_accepted' THEN
    RAISE EXCEPTION 'non-Accepted admission must not convert: %',v;
  END IF;
  SELECT public.rpc_convert_admission_to_student('other-school-token',1,NULL,NULL,'Pending') INTO v;
  IF v->>'error'<>'not_found' THEN
    RAISE EXCEPTION 'cross-school admission must not be visible: %',v;
  END IF;

  -- Any unrelated Paid invoice for the same Student must not bypass the linked-invoice gate.
  INSERT INTO invoices(id,school_id,student_id,status,total_amount,paid_amount,notes)
  VALUES (18,'S-A',v_student,'Paid',500,500,'Tuition');
  SELECT public.rpc_activate_student('admin-token',v_student) INTO v;
  IF v->>'error'<>'registration_invoice_not_linked' THEN
    RAISE EXCEPTION 'an unrelated Paid invoice must not activate a student: %',v;
  END IF;

  -- A different student's invoice cannot be linked to this admission.
  SELECT public.rpc_link_admission_invoice('admin-token',1,10) INTO v;
  IF v->>'error'<>'invoice_student_mismatch' THEN
    RAISE EXCEPTION 'invoice student mismatch must be rejected: %',v;
  END IF;

  -- A normal tuition invoice must not be linkable as the Registration Invoice.
  INSERT INTO invoices(id,school_id,student_id,status,total_amount,paid_amount,notes)
  VALUES (19,'S-A',v_student,'Paid',200,200,'Tuition');
  SELECT public.rpc_link_admission_invoice('admin-token',1,19) INTO v;
  IF v->>'error'<>'registration_invoice_required' THEN
    RAISE EXCEPTION 'non-registration invoice must be rejected: %',v;
  END IF;

  -- Invoice notes are used by the existing UI as the Registration marker.
  INSERT INTO invoices(id,school_id,student_id,status,total_amount,paid_amount,notes)
  VALUES (20,'S-A',v_student,'Unpaid',200,0,'Registration');
  SELECT public.rpc_link_admission_invoice('admin-token',1,20) INTO v;
  IF v->>'ok'<>'true' THEN RAISE EXCEPTION 'valid registration invoice link failed: %',v; END IF;
  IF NOT EXISTS(SELECT 1 FROM invoices WHERE id=20 AND invoice_type='registration') THEN
    RAISE EXCEPTION 'linking must persist invoice_type=registration';
  END IF;

  -- The typed invoice discriminator remains authoritative if staff later edit free-text notes.
  UPDATE invoices SET notes='Registration payment for 2026 intake' WHERE id=20;

  -- Unpaid linked invoice must not activate.
  SELECT public.rpc_activate_student('admin-token',v_student) INTO v;
  IF v->>'error'<>'registration_fee_not_paid' THEN
    RAISE EXCEPTION 'unpaid linked registration invoice must block activation: %',v;
  END IF;
  UPDATE invoices SET status='Paid',paid_amount=200 WHERE id=20;
  SELECT public.rpc_activate_student('admin-token',v_student) INTO v;
  IF v->>'ok'<>'true' OR v#>>'{student,status}'<>'Active' THEN
    RAISE EXCEPTION 'fully paid exact registration invoice should activate: %',v;
  END IF;
  IF NOT EXISTS(SELECT 1 FROM audit_log WHERE action='student.activate' AND payload->>'registration_invoice_id'='20') THEN
    RAISE EXCEPTION 'activation audit event must reference exact invoice';
  END IF;

  -- Activation is Admin/Super Admin only, even when students.edit helper allows the role.
  UPDATE admissions SET status='Enrolled',converted_student_id='STU-ASSIST',registration_invoice_id=11 WHERE id=2;
  SELECT public.rpc_activate_student('assist-token','STU-ASSIST') INTO v;
  IF v->>'error'<>'permission_denied' THEN
    RAISE EXCEPTION 'non-admin activation must be denied: %',v;
  END IF;

  IF NOT EXISTS(SELECT 1 FROM audit_log WHERE action='admission.convert_to_student' AND payload->>'student_id'=v_student) THEN
    RAISE EXCEPTION 'conversion audit event missing';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM audit_log WHERE action='admission.registration_invoice.link' AND payload->>'invoice_id'='20') THEN
    RAISE EXCEPTION 'registration invoice link audit event missing';
  END IF;
END
$admissions_test$;

DO $acl_test$
BEGIN
  IF NOT has_function_privilege('anon','public.rpc_convert_admission_to_student(text,bigint,text,text,text)','EXECUTE')
     OR NOT has_function_privilege('authenticated','public.rpc_activate_student(text,text)','EXECUTE') THEN
    RAISE EXCEPTION 'browser RPC execute grants must be preserved';
  END IF;
  IF EXISTS (
    SELECT 1
      FROM pg_proc p, LATERAL aclexplode(p.proacl) acl
     WHERE p.oid = 'public.rpc_activate_student(text,text)'::regprocedure
       AND acl.grantee = 0
       AND acl.privilege_type = 'EXECUTE'
  ) THEN
    RAISE EXCEPTION 'PUBLIC must not inherit activation RPC execute';
  END IF;
END
$acl_test$;

ROLLBACK;
