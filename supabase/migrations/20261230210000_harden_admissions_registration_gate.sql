-- Enforce the Admissions registration-fee gate at the database boundary.
-- Keep RPC signatures and browser execute grants compatible with current clients.
BEGIN;

ALTER TABLE public.invoices
  ADD COLUMN IF NOT EXISTS invoice_type text NOT NULL DEFAULT 'general';

DO $invoice_type_constraint$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid = 'public.invoices'::regclass
       AND conname = 'invoices_invoice_type_check'
  ) THEN
    ALTER TABLE public.invoices
      ADD CONSTRAINT invoices_invoice_type_check
      CHECK (invoice_type IN ('general', 'registration'));
  END IF;
END
$invoice_type_constraint$;

-- Preserve existing valid Admission links as typed registration invoices.
UPDATE public.invoices i
   SET invoice_type = 'registration'
 WHERE EXISTS (
   SELECT 1
     FROM public.admissions a
    WHERE a.registration_invoice_id = i.id
      AND a.school_id = i.school_id
      AND a.converted_student_id = i.student_id
      AND lower(trim(COALESCE(i.notes, ''))) IN ('registration', 'registration fee')
 );

CREATE UNIQUE INDEX IF NOT EXISTS admissions_registration_invoice_unique
  ON public.admissions(registration_invoice_id)
  WHERE registration_invoice_id IS NOT NULL;

CREATE OR REPLACE FUNCTION public.rpc_convert_admission_to_student(
  p_session_token text,
  p_id bigint,
  p_class text DEFAULT NULL::text,
  p_home_color text DEFAULT NULL::text,
  p_status text DEFAULT 'Pending'::text
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $function$
DECLARE
  v_sess record;
  v_adm record;
  v_final_class text;
  v_student_id text;
  v_student record;
BEGIN
  IF NOT private.web_has_permission(p_session_token, 'admissions.manage', NULL, NULL) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'permission_denied');
  END IF;

  SELECT s.teacher_id, s.school_id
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

  IF v_sess IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_session');
  END IF;

  SELECT *
    INTO v_adm
    FROM public.admissions
   WHERE id = p_id
     AND school_id = v_sess.school_id
   FOR UPDATE;

  IF v_adm IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'not_found');
  END IF;
  IF v_adm.converted_student_id IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'already_converted',
      'existing_student_id', v_adm.converted_student_id);
  END IF;
  IF v_adm.status <> 'Accepted' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'admission_not_accepted');
  END IF;

  v_final_class := COALESCE(NULLIF(trim(p_class), ''), v_adm.desired_class);
  IF v_final_class IS NULL OR trim(v_final_class) = '' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'class_required');
  END IF;

  v_student_id := 'STU-' || to_char(now(), 'YYYYMMDDHH24MISS') || '-' ||
                  substr(md5(random()::text), 1, 4);

  INSERT INTO public.students (
    student_id, school_id, name_local, name_mm, name_en, class,
    gender, date_of_birth, dob, home_color, house_color, house,
    parent_name, parent_phone, parent_email, status, enrollment_date, photo_url
  ) VALUES (
    v_student_id, v_sess.school_id, v_adm.applicant_name_local,
    COALESCE(v_adm.applicant_name_local, v_adm.applicant_name_en),
    v_adm.applicant_name_en, v_final_class, v_adm.gender,
    v_adm.date_of_birth, v_adm.date_of_birth, p_home_color, p_home_color,
    p_home_color, v_adm.parent_name, v_adm.parent_phone, v_adm.parent_email,
    'Pending', current_date, v_adm.applicant_photo_url
  )
  RETURNING * INTO v_student;

  UPDATE public.admissions
     SET status = 'Enrolled',
         converted_student_id = v_student_id,
         registration_invoice_id = NULL
   WHERE id = p_id
     AND school_id = v_sess.school_id
   RETURNING * INTO v_adm;

  INSERT INTO public.audit_log(source, actor, action, school_id, payload)
  VALUES (
    'web', v_sess.teacher_id, 'admission.convert_to_student', v_sess.school_id,
    jsonb_build_object(
      'admission_id', p_id, 'student_id', v_student_id,
      'class', v_final_class, 'student_status', 'Pending'
    )
  );

  RETURN jsonb_build_object(
    'ok', true,
    'student', jsonb_build_object(
      'student_id', v_student.student_id, 'name_mm', v_student.name_mm,
      'name_en', v_student.name_en, 'name_local', v_student.name_local,
      'class', v_student.class, 'grade', v_student.grade, 'gender', v_student.gender,
      'date_of_birth', v_student.date_of_birth, 'status', v_student.status,
      'photo_url', v_student.photo_url, 'house', v_student.house,
      'home_color', v_student.home_color, 'parent_name', v_student.parent_name,
      'parent_phone', v_student.parent_phone, 'parent_phone2', v_student.parent_phone2,
      'parent_email', v_student.parent_email, 'enrollment_date', v_student.enrollment_date
    ),
    'admission', jsonb_build_object(
      'id', v_adm.id, 'status', v_adm.status,
      'converted_student_id', v_adm.converted_student_id
    )
  );
END
$function$;

CREATE OR REPLACE FUNCTION public.rpc_link_admission_invoice(
  p_session_token text,
  p_id bigint,
  p_invoice_id bigint
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $function$
DECLARE
  v_sess record;
  v_adm record;
  v_inv record;
BEGIN
  IF NOT private.web_has_permission(p_session_token, 'admissions.manage', NULL, NULL) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'permission_denied');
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

  IF v_sess IS NULL OR v_sess.role NOT IN ('admin', 'super_admin') THEN
    RETURN jsonb_build_object('ok', false, 'error', 'permission_denied');
  END IF;

  SELECT *
    INTO v_adm
    FROM public.admissions
   WHERE id = p_id
     AND school_id = v_sess.school_id
   FOR UPDATE;

  IF v_adm IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'not_found');
  END IF;
  IF v_adm.converted_student_id IS NULL OR v_adm.status <> 'Enrolled' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'student_not_converted');
  END IF;

  SELECT *
    INTO v_inv
    FROM public.invoices
   WHERE id = p_invoice_id
     AND school_id = v_sess.school_id
   FOR UPDATE;

  IF v_inv IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invoice_not_found');
  END IF;
  IF v_inv.student_id <> v_adm.converted_student_id THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invoice_student_mismatch');
  END IF;
  IF v_inv.status = 'Cancelled' OR v_inv.total_amount <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_registration_invoice');
  END IF;
  IF lower(trim(COALESCE(v_inv.notes, ''))) NOT IN ('registration', 'registration fee') THEN
    RETURN jsonb_build_object('ok', false, 'error', 'registration_invoice_required');
  END IF;
  IF v_adm.registration_invoice_id IS NOT NULL
     AND v_adm.registration_invoice_id <> p_invoice_id THEN
    RETURN jsonb_build_object('ok', false, 'error', 'registration_invoice_already_linked');
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.admissions other
     WHERE other.registration_invoice_id = p_invoice_id
       AND other.id <> p_id
  ) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invoice_already_linked');
  END IF;

  UPDATE public.invoices
     SET invoice_type = 'registration'
   WHERE id = p_invoice_id
     AND school_id = v_sess.school_id
   RETURNING * INTO v_inv;

  UPDATE public.admissions
     SET registration_invoice_id = p_invoice_id
   WHERE id = p_id
     AND school_id = v_sess.school_id
   RETURNING * INTO v_adm;

  INSERT INTO public.audit_log(source, actor, action, school_id, payload)
  VALUES (
    'web', v_sess.teacher_id, 'admission.registration_invoice.link',
    v_sess.school_id,
    jsonb_build_object(
      'admission_id', p_id, 'student_id', v_adm.converted_student_id,
      'invoice_id', p_invoice_id, 'invoice_total', v_inv.total_amount
    )
  );

  RETURN jsonb_build_object('ok', true, 'admission', to_jsonb(v_adm));
END
$function$;

CREATE OR REPLACE FUNCTION public.rpc_activate_student(
  p_session_token text,
  p_student_id text
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $function$
DECLARE
  v_sess record;
  v_adm record;
  v_inv record;
  v_student record;
BEGIN
  IF NOT private.web_has_student_permission(p_session_token, 'students.edit', p_student_id) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'permission_denied');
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

  IF v_sess IS NULL OR v_sess.role NOT IN ('admin', 'super_admin') THEN
    RETURN jsonb_build_object('ok', false, 'error', 'permission_denied');
  END IF;

  SELECT *
    INTO v_student
    FROM public.students
   WHERE student_id = p_student_id
     AND school_id = v_sess.school_id
   FOR UPDATE;

  IF v_student IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'not_found');
  END IF;
  IF v_student.status <> 'Pending' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'student_not_pending');
  END IF;

  SELECT *
    INTO v_adm
    FROM public.admissions
   WHERE converted_student_id = p_student_id
     AND school_id = v_sess.school_id
     AND status = 'Enrolled'
   FOR UPDATE;

  IF v_adm IS NULL OR v_adm.registration_invoice_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'registration_invoice_not_linked');
  END IF;

  SELECT *
    INTO v_inv
    FROM public.invoices
   WHERE id = v_adm.registration_invoice_id
     AND school_id = v_sess.school_id
     AND student_id = p_student_id
   FOR UPDATE;

  IF v_inv IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'registration_invoice_not_found');
  END IF;
  -- invoice_type is the durable discriminator set when the Admission link is created.
  -- Do not re-interpret the editable free-text notes field during activation.
  IF v_inv.invoice_type <> 'registration'
     OR v_inv.status <> 'Paid'
     OR v_inv.paid_amount < v_inv.total_amount
     OR v_inv.total_amount <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'registration_fee_not_paid',
      'message', 'The linked Registration Invoice must be fully Paid before activation.');
  END IF;

  UPDATE public.students
     SET status = 'Active',
         qr_token = COALESCE(qr_token, encode(extensions.gen_random_bytes(20), 'hex'))
   WHERE student_id = p_student_id
     AND school_id = v_sess.school_id
     AND status = 'Pending'
   RETURNING * INTO v_student;

  IF v_student IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'student_not_pending');
  END IF;

  INSERT INTO public.audit_log(source, actor, action, school_id, payload)
  VALUES (
    'web', v_sess.teacher_id, 'student.activate', v_sess.school_id,
    jsonb_build_object(
      'student_id', p_student_id, 'admission_id', v_adm.id,
      'registration_invoice_id', v_inv.id,
      'registration_invoice_total', v_inv.total_amount,
      'paid_amount', v_inv.paid_amount
    )
  );

  RETURN jsonb_build_object(
    'ok', true,
    'student', jsonb_build_object(
      'student_id', v_student.student_id, 'name_mm', v_student.name_mm,
      'name_en', v_student.name_en, 'name_local', v_student.name_local,
      'class', v_student.class, 'grade', v_student.grade, 'gender', v_student.gender,
      'date_of_birth', v_student.date_of_birth, 'status', v_student.status,
      'photo_url', v_student.photo_url, 'house', v_student.house,
      'home_color', v_student.home_color, 'parent_name', v_student.parent_name,
      'parent_phone', v_student.parent_phone, 'parent_phone2', v_student.parent_phone2,
      'parent_email', v_student.parent_email, 'enrollment_date', v_student.enrollment_date
    )
  );
END
$function$;

REVOKE ALL ON FUNCTION public.rpc_convert_admission_to_student(text,bigint,text,text,text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.rpc_link_admission_invoice(text,bigint,bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.rpc_activate_student(text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.rpc_convert_admission_to_student(text,bigint,text,text,text) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.rpc_link_admission_invoice(text,bigint,bigint) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.rpc_activate_student(text,text) TO anon, authenticated, service_role;

COMMIT;
