-- Remove long-lived student and applicant photo object URLs from browser RPC payloads.
-- Preserve existing authorization checks, tenant filters, and UI-required identifiers.
BEGIN;

CREATE OR REPLACE FUNCTION public.rpc_get_student_by_id(
  p_session_token text,
  p_student_id text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $function$
DECLARE
  v_sess record;
  v_row  record;
BEGIN
  IF NOT private.web_has_permission(p_session_token, 'students.view', NULL, NULL) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'permission_denied');
  END IF;

  SELECT s.teacher_id, s.school_id
    INTO v_sess
    FROM public.app_web_sessions s
    JOIN public.teachers t
      ON t.teacher_id = s.teacher_id
   WHERE s.session_token = p_session_token
     AND s.expires_at > now()
     AND t.status = 'active'
   LIMIT 1;

  IF v_sess IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_session');
  END IF;

  SELECT *
    INTO v_row
    FROM public.students
   WHERE student_id = p_student_id
     AND school_id = v_sess.school_id;

  IF v_row IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'not_found');
  END IF;

  RETURN jsonb_build_object(
    'ok', true,
    'student', jsonb_build_object(
      'student_id', v_row.student_id,
      'name_mm', v_row.name_mm,
      'name_en', v_row.name_en,
      'name_local', v_row.name_local,
      'class', v_row.class,
      'grade', v_row.grade,
      'gender', v_row.gender,
      'date_of_birth', v_row.date_of_birth,
      'status', v_row.status,
      'photo_source_available', v_row.photo_url IS NOT NULL,
      'house', v_row.house,
      'home_color', v_row.home_color
    )
  );
END
$function$;

CREATE OR REPLACE FUNCTION public.rpc_get_students(
  p_session_token text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $function$
DECLARE
  v_sess record;
  v_rows jsonb;
BEGIN
  SELECT s.school_id
    INTO v_sess
    FROM public.app_web_sessions s
    JOIN public.teachers t
      ON t.teacher_id = s.teacher_id
     AND t.school_id = s.school_id
     AND t.role = s.role
   WHERE s.session_token = p_session_token
     AND s.expires_at > now()
     AND t.status = 'active'
   LIMIT 1;

  IF v_sess IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_session');
  END IF;

  IF NOT private.web_has_permission(p_session_token, 'students.view', NULL, NULL) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'permission_denied');
  END IF;

  SELECT coalesce(
    jsonb_agg(
      jsonb_build_object(
        'student_id', x.student_id,
        'name_mm', x.name_mm,
        'name_en', x.name_en,
        'name_local', x.name_local,
        'class', x.class,
        'grade', x.grade,
        'gender', x.gender,
        'date_of_birth', x.date_of_birth,
        'status', x.status,
        'parent_name', x.parent_name,
        'parent_tg_id', x.parent_tg_id,
        'parent_phone', x.parent_phone,
        'parent_phone2', x.parent_phone2,
        'parent_email', x.parent_email,
        'photo_source_available', x.photo_url IS NOT NULL,
        'home_color', x.home_color
      )
      ORDER BY x.class, x.name_en
    ),
    '[]'::jsonb
  )
    INTO v_rows
  FROM public.students x
  WHERE x.school_id = v_sess.school_id
    AND x.status = 'Active';

  RETURN jsonb_build_object('ok', true, 'rows', v_rows);
END;
$function$;

create or replace function public.rpc_set_student_photo(p_session_token text, p_student_id text, p_photo_url text)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare
  v_sess record;
  v_row record;
begin
  select s.teacher_id, s.school_id, s.role
    into v_sess
    from public.app_web_sessions s
    join public.teachers t
      on t.teacher_id = s.teacher_id
     and t.school_id = s.school_id
     and t.role = s.role
   where s.session_token = p_session_token
     and s.expires_at > now()
     and t.status = 'active'
   limit 1;

  if v_sess is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_session');
  end if;

  if not private.web_has_permission(
    p_session_token,
    'students.edit',
    null,
    null
  ) then
    return jsonb_build_object('ok', false, 'error', 'permission_denied');
  end if;

  if p_student_id is null or trim(p_student_id) = '' then
    return jsonb_build_object('ok', false, 'error', 'student_id_required');
  end if;

  update public.students
     set photo_url = p_photo_url,
         updated_at = now()
   where student_id = p_student_id
     and school_id = v_sess.school_id
  returning * into v_row;

  if v_row is null then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;

  return jsonb_build_object(
    'ok', true,
    'student', jsonb_build_object(
      'student_id', v_row.student_id,
      'name_en', v_row.name_en,
      'name_local', v_row.name_local,
      'class', v_row.class,
      'status', v_row.status,
      'photo_source_available', v_row.photo_url IS NOT NULL
    )
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.rpc_get_admissions(p_session_token text, p_status text DEFAULT NULL::text, p_class text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_sess record;
  v_rows jsonb;
BEGIN
  IF NOT private.web_has_permission(p_session_token, 'admissions.view', NULL, NULL) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'permission_denied');
  END IF;
  SELECT s.teacher_id, s.school_id INTO v_sess
    FROM public.app_web_sessions s
    JOIN public.teachers t ON t.teacher_id = s.teacher_id
   WHERE s.session_token = p_session_token
     AND s.expires_at > now()
     AND t.status = 'active'
   LIMIT 1;

  IF v_sess IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_session');
  END IF;

  SELECT COALESCE(jsonb_agg(jsonb_build_object('id', a.id, 'applicant_name_en', a.applicant_name_en, 'applicant_name_local', a.applicant_name_local, 'date_of_birth', a.date_of_birth, 'gender', a.gender, 'desired_class', a.desired_class, 'parent_name', a.parent_name, 'parent_phone', a.parent_phone, 'parent_email', a.parent_email, 'application_date', a.application_date, 'status', a.status, 'interview_date', a.interview_date, 'source', a.source, 'notes', a.notes, 'converted_student_id', a.converted_student_id, 'applicant_photo_available', a.applicant_photo_url IS NOT NULL, 'registration_invoice_id', a.registration_invoice_id) ORDER BY a.application_date DESC, a.id DESC), '[]'::jsonb)
    INTO v_rows
    FROM public.admissions a
   WHERE a.school_id = v_sess.school_id
     AND (p_status IS NULL OR p_status = 'All' OR a.status = p_status)
     AND (p_class  IS NULL OR p_class  = 'All' OR a.desired_class = p_class);

  RETURN jsonb_build_object('ok', true, 'rows', v_rows);
END $function$;

create or replace function public.rpc_get_admission_detail(p_session_token text, p_id bigint)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare
  v_sess record;
  v_row record;
begin
  if not private.web_has_permission(p_session_token, 'admissions.view', null, null) then
    return jsonb_build_object('ok', false, 'error', 'permission_denied');
  end if;

  select s.teacher_id, s.school_id into v_sess
    from public.app_web_sessions s
    join public.teachers t on t.teacher_id = s.teacher_id
   where s.session_token = p_session_token
     and s.expires_at > now()
     and t.status = 'active'
   limit 1;

  if v_sess is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_session');
  end if;

  select * into v_row from public.admissions
   where id = p_id and school_id = v_sess.school_id;

  if v_row is null then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;

  return jsonb_build_object(
    'ok', true,
    'admission', jsonb_build_object(
      'id', v_row.id,
      'applicant_name_en', v_row.applicant_name_en,
      'applicant_name_local', v_row.applicant_name_local,
      'date_of_birth', v_row.date_of_birth,
      'gender', v_row.gender,
      'desired_class', v_row.desired_class,
      'parent_name', v_row.parent_name,
      'parent_phone', v_row.parent_phone,
      'parent_email', v_row.parent_email,
      'application_date', v_row.application_date,
      'status', v_row.status,
      'interview_date', v_row.interview_date,
      'source', v_row.source,
      'notes', v_row.notes,
      'converted_student_id', v_row.converted_student_id,
      'applicant_photo_available', v_row.applicant_photo_url IS NOT NULL,
      'registration_invoice_id', v_row.registration_invoice_id
    )
  );
end
$function$;

CREATE OR REPLACE FUNCTION public.rpc_create_admission(p_session_token text, p_applicant_name_en text, p_applicant_name_local text DEFAULT NULL::text, p_date_of_birth date DEFAULT NULL::date, p_gender text DEFAULT NULL::text, p_desired_class text DEFAULT NULL::text, p_parent_name text DEFAULT NULL::text, p_parent_phone text DEFAULT NULL::text, p_parent_email text DEFAULT NULL::text, p_application_date date DEFAULT NULL::date, p_source text DEFAULT NULL::text, p_notes text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_sess record;
  v_row  record;
BEGIN
  IF NOT private.web_has_permission(p_session_token, 'admissions.manage', NULL, NULL) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'permission_denied');
  END IF;
  SELECT s.teacher_id, s.school_id INTO v_sess
    FROM public.app_web_sessions s
    JOIN public.teachers t ON t.teacher_id = s.teacher_id
   WHERE s.session_token = p_session_token
     AND s.expires_at > now()
     AND t.status = 'active'
   LIMIT 1;

  IF v_sess IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_session');
  END IF;

  IF p_applicant_name_en IS NULL OR trim(p_applicant_name_en) = '' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'name_required');
  END IF;

  INSERT INTO public.admissions (
    school_id, applicant_name_en, applicant_name_local, date_of_birth, gender,
    desired_class, parent_name, parent_phone, parent_email,
    application_date, source, notes, created_by
  ) VALUES (
    v_sess.school_id, trim(p_applicant_name_en), nullif(trim(p_applicant_name_local), ''),
    p_date_of_birth, p_gender, nullif(trim(p_desired_class), ''),
    nullif(trim(p_parent_name), ''), nullif(trim(p_parent_phone), ''), nullif(trim(p_parent_email), ''),
    COALESCE(p_application_date, current_date), nullif(trim(p_source), ''), nullif(trim(p_notes), ''),
    v_sess.teacher_id
  )
  RETURNING * INTO v_row;

  RETURN jsonb_build_object('ok', true, 'admission', jsonb_build_object('id', v_row.id));
END $function$;

CREATE OR REPLACE FUNCTION public.rpc_update_admission_status(p_session_token text, p_id bigint, p_status text, p_interview_date date DEFAULT NULL::date, p_notes text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_sess record;
  v_row  record;
BEGIN
  IF NOT private.web_has_permission(p_session_token, 'admissions.manage', NULL, NULL) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'permission_denied');
  END IF;
  SELECT s.teacher_id, s.school_id INTO v_sess
    FROM public.app_web_sessions s
    JOIN public.teachers t ON t.teacher_id = s.teacher_id
   WHERE s.session_token = p_session_token
     AND s.expires_at > now()
     AND t.status = 'active'
   LIMIT 1;

  IF v_sess IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_session');
  END IF;

  IF p_status IS NULL OR NOT (p_status = ANY (ARRAY[
    'Applied','Interview Scheduled','Interview Done','Accepted','Waitlisted','Rejected','Enrolled','Withdrawn'
  ])) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_status');
  END IF;

  IF p_status = 'Enrolled' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'use_convert_endpoint',
      'message', 'Use rpc_convert_admission_to_student to move an applicant to Enrolled.');
  END IF;

  UPDATE public.admissions SET
    status         = p_status,
    interview_date = COALESCE(p_interview_date, interview_date),
    notes          = COALESCE(nullif(trim(p_notes), ''), notes)
  WHERE id = p_id AND school_id = v_sess.school_id
  RETURNING * INTO v_row;

  IF v_row IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'not_found');
  END IF;

  RETURN jsonb_build_object('ok', true, 'admission', jsonb_build_object('id', v_row.id, 'applicant_photo_available', v_row.applicant_photo_url IS NOT NULL));
END $function$;

CREATE OR REPLACE FUNCTION public.rpc_update_admission(p_session_token text, p_id bigint, p_applicant_name_en text DEFAULT NULL::text, p_applicant_name_local text DEFAULT NULL::text, p_date_of_birth date DEFAULT NULL::date, p_gender text DEFAULT NULL::text, p_desired_class text DEFAULT NULL::text, p_parent_name text DEFAULT NULL::text, p_parent_phone text DEFAULT NULL::text, p_parent_email text DEFAULT NULL::text, p_source text DEFAULT NULL::text, p_notes text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_sess record;
  v_row  record;
BEGIN
  IF NOT private.web_has_permission(p_session_token, 'admissions.manage', NULL, NULL) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'permission_denied');
  END IF;
  SELECT s.teacher_id, s.school_id INTO v_sess
    FROM public.app_web_sessions s
    JOIN public.teachers t ON t.teacher_id = s.teacher_id
   WHERE s.session_token = p_session_token
     AND s.expires_at > now()
     AND t.status = 'active'
   LIMIT 1;

  IF v_sess IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_session');
  END IF;

  UPDATE public.admissions SET
    applicant_name_en    = COALESCE(nullif(trim(p_applicant_name_en), ''), applicant_name_en),
    applicant_name_local = COALESCE(nullif(trim(p_applicant_name_local), ''), applicant_name_local),
    date_of_birth        = COALESCE(p_date_of_birth, date_of_birth),
    gender               = COALESCE(p_gender, gender),
    desired_class        = COALESCE(nullif(trim(p_desired_class), ''), desired_class),
    parent_name          = COALESCE(nullif(trim(p_parent_name), ''), parent_name),
    parent_phone         = COALESCE(nullif(trim(p_parent_phone), ''), parent_phone),
    parent_email         = COALESCE(nullif(trim(p_parent_email), ''), parent_email),
    source               = COALESCE(nullif(trim(p_source), ''), source),
    notes                = COALESCE(nullif(trim(p_notes), ''), notes)
  WHERE id = p_id AND school_id = v_sess.school_id
  RETURNING * INTO v_row;

  IF v_row IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'not_found');
  END IF;

  RETURN jsonb_build_object('ok', true, 'admission', jsonb_build_object('id', v_row.id, 'applicant_photo_available', v_row.applicant_photo_url IS NOT NULL));
END $function$;

CREATE OR REPLACE FUNCTION public.rpc_link_admission_invoice(p_session_token text, p_id bigint, p_invoice_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v_sess record; v_row record; v_inv record;
BEGIN
  IF NOT private.web_has_permission(p_session_token, 'admissions.manage', NULL, NULL) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'permission_denied');
  END IF;
  select s.teacher_id, s.school_id into v_sess
    from public.app_web_sessions s
    join public.teachers t on t.teacher_id = s.teacher_id
   where s.session_token = p_session_token
     and s.expires_at > now()
     and t.status = 'active'
     and t.role in ('admin','super_admin')
   limit 1;
  if v_sess is null then return jsonb_build_object('ok', false, 'error', 'invalid_session'); end if;
  select * into v_inv from public.invoices where id = p_invoice_id and school_id = v_sess.school_id;
  if v_inv is null then return jsonb_build_object('ok', false, 'error', 'invoice_not_found'); end if;
  update public.admissions set registration_invoice_id = p_invoice_id
   where id = p_id and school_id = v_sess.school_id
   returning * into v_row;
  if v_row is null then return jsonb_build_object('ok', false, 'error', 'not_found'); end if;
  return jsonb_build_object('ok', true, 'admission', jsonb_build_object('id', v_row.id, 'applicant_photo_available', v_row.applicant_photo_url IS NOT NULL));
end
$function$;

CREATE OR REPLACE FUNCTION public.rpc_set_admission_photo(p_session_token text, p_id bigint, p_photo_url text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_sess record;
  v_row  record;
BEGIN
  IF NOT private.web_has_permission(p_session_token, 'admissions.manage', NULL, NULL) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'permission_denied');
  END IF;
  SELECT s.teacher_id, s.school_id INTO v_sess
    FROM public.app_web_sessions s
    JOIN public.teachers t ON t.teacher_id = s.teacher_id
   WHERE s.session_token = p_session_token
     AND s.expires_at > now()
     AND t.status = 'active'
   LIMIT 1;

  IF v_sess IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_session');
  END IF;

  UPDATE public.admissions
     SET applicant_photo_url = p_photo_url
   WHERE id = p_id AND school_id = v_sess.school_id
   RETURNING * INTO v_row;

  IF v_row IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'not_found');
  END IF;

  RETURN jsonb_build_object('ok', true, 'admission', jsonb_build_object('id', v_row.id, 'applicant_photo_available', v_row.applicant_photo_url IS NOT NULL));
END $function$;

CREATE OR REPLACE FUNCTION public.rpc_convert_admission_to_student(p_session_token text, p_id bigint, p_class text DEFAULT NULL::text, p_home_color text DEFAULT NULL::text, p_status text DEFAULT 'Pending'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
DECLARE
  v_sess  record;
  v_adm   record;
  v_final_class text;
  v_student_id  text;
  v_student     record;
BEGIN
  IF NOT private.web_has_permission(p_session_token, 'admissions.manage', NULL, NULL) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'permission_denied');
  END IF;
  SELECT s.teacher_id, s.school_id INTO v_sess
    FROM public.app_web_sessions s
    JOIN public.teachers t ON t.teacher_id = s.teacher_id
   WHERE s.session_token = p_session_token
     AND s.expires_at > now()
     AND t.status = 'active'
   LIMIT 1;

  IF v_sess IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_session');
  END IF;

  SELECT * INTO v_adm FROM public.admissions
   WHERE id = p_id AND school_id = v_sess.school_id;

  IF v_adm IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'not_found');
  END IF;

  IF v_adm.converted_student_id IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'already_converted',
      'existing_student_id', v_adm.converted_student_id);
  END IF;

  v_final_class := COALESCE(nullif(trim(p_class), ''), v_adm.desired_class);
  IF v_final_class IS NULL OR trim(v_final_class) = '' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'class_required');
  END IF;

  v_student_id := 'STU-' || to_char(now(), 'YYYYMMDDHH24MISS') || '-' || substr(md5(random()::text), 1, 4);

  INSERT INTO public.students (
    student_id, school_id, name_local, name_mm, name_en, class,
    gender, date_of_birth, dob, home_color, house_color, house,
    parent_name, parent_phone, parent_email, status, enrollment_date, photo_url
  ) VALUES (
    v_student_id, v_sess.school_id, v_adm.applicant_name_local,
    COALESCE(v_adm.applicant_name_local, v_adm.applicant_name_en), v_adm.applicant_name_en, v_final_class,
    v_adm.gender, v_adm.date_of_birth, v_adm.date_of_birth, p_home_color, p_home_color, p_home_color,
    v_adm.parent_name, v_adm.parent_phone, v_adm.parent_email,
    COALESCE(nullif(trim(p_status), ''), 'Pending'), current_date, v_adm.applicant_photo_url
  )
  RETURNING * INTO v_student;

  UPDATE public.admissions
     SET status = 'Enrolled', converted_student_id = v_student_id
   WHERE id = p_id
   RETURNING * INTO v_adm;

  RETURN jsonb_build_object('ok', true, 'student', jsonb_build_object('student_id', v_student.student_id), 'admission', jsonb_build_object('id', v_adm.id, 'status', v_adm.status));
END $function$;

CREATE OR REPLACE FUNCTION public.rpc_parent_google_login(p_qr_token text, p_google_email text, p_device_ua text DEFAULT NULL::text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'extensions', 'pg_temp'
AS $function$
DECLARE
  v_student record;
  v_token text;
BEGIN
  IF p_qr_token IS NULL OR p_google_email IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'missing_params');
  END IF;

  SELECT st.student_id, st.name_en, st.name_local, st.class,
         st.parent_email, st.school_id, st.status, sc.school_name
    INTO v_student
    FROM public.students st
    JOIN public.schools sc
      ON sc.school_id = st.school_id
     AND sc.status = 'active'
   WHERE st.qr_token = p_qr_token
     AND st.status = 'Active';

  IF v_student IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_or_inactive');
  END IF;

  IF v_student.parent_email IS NULL OR trim(v_student.parent_email) = ''
     OR lower(trim(v_student.parent_email)) <> lower(trim(p_google_email)) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'email_mismatch');
  END IF;

  v_token := encode(extensions.gen_random_bytes(32), 'hex');
  INSERT INTO public.parent_sessions (session_token, student_id, school_id, parent_email, device_ua)
  VALUES (v_token, v_student.student_id, v_student.school_id, lower(trim(p_google_email)), p_device_ua);

  RETURN jsonb_build_object(
    'ok', true,
    'session_token', v_token,
    'student', jsonb_strip_nulls(jsonb_build_object(
      'student_id', v_student.student_id,
      'name_en', v_student.name_en,
      'name_local', v_student.name_local,
      'class', v_student.class,
      'photo_source_available', (SELECT st.photo_url IS NOT NULL FROM public.students st WHERE st.student_id = v_student.student_id AND st.school_id = v_student.school_id),
      'school_name', v_student.school_name
    ))
  );
END
$function$;

CREATE OR REPLACE FUNCTION public.rpc_parent_get_dashboard(p_session_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
DECLARE
  v_sess             record;
  v_student          record;
  v_attendance       jsonb;
  v_grades           jsonb;
  v_invoices         jsonb;
  v_upcoming_exams   jsonb;
  v_leave_requests   jsonb;
  v_parent_messages  jsonb;
  v_timetable        jsonb;
  v_events           jsonb;
BEGIN
  SELECT * INTO v_sess
    FROM public.parent_sessions
   WHERE session_token = p_session_token
     AND expires_at > now();

  IF v_sess IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_session');
  END IF;

  UPDATE public.parent_sessions
     SET last_seen_at = now()
   WHERE session_token = p_session_token;

  SELECT st.student_id, st.name_en, st.name_local, st.class,
         st.school_id, sc.school_name
    INTO v_student
    FROM public.students st
    JOIN public.schools sc
      ON sc.school_id = st.school_id
     AND sc.status = 'active'
   WHERE st.student_id = v_sess.student_id
     AND st.school_id = v_sess.school_id
     AND st.status = 'Active';

  IF v_student IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'student_not_found');
  END IF;

  SELECT COALESCE(jsonb_agg(
           jsonb_build_object('date', a.date, 'status', a.status)
           ORDER BY a.date DESC
         ), '[]'::jsonb)
    INTO v_attendance
    FROM (
      SELECT date, status
        FROM public.attendance
       WHERE student_id = v_sess.student_id
         AND school_id = v_student.school_id
       ORDER BY date DESC
    ) a;

  -- Preserve complete historical attendance/grade rows for compatibility.
  -- Payload minimization is done by selecting only UI-required fields; caps are
  -- reserved for future-facing/structural collections below.
  SELECT COALESCE(jsonb_agg(
           jsonb_build_object(
             'subject', x.subject_name,
             'assessment', x.title,
             'percentage', x.percentage,
             'letter_grade', x.letter_grade,
             'date', x.date
           )
           ORDER BY x.date DESC
         ), '[]'::jsonb)
    INTO v_grades
    FROM (
      SELECT sub.subject_name, asmt.title, g.percentage, g.letter_grade, asmt.date
        FROM public.grades g
        JOIN public.assessments asmt ON asmt.id = g.assessment_id
        JOIN public.subjects sub ON sub.id = asmt.subject_id
       WHERE g.student_id = v_sess.student_id
         AND g.school_id = v_student.school_id
       ORDER BY asmt.date DESC
    ) x;

  SELECT COALESCE(jsonb_agg(
           jsonb_build_object(
             'subject', x.subject_name,
             'title', x.title,
             'date', x.date,
             'start_time', x.start_time,
             'end_time', x.end_time
           )
           ORDER BY x.date ASC, x.start_time ASC NULLS LAST, x.id ASC
         ), '[]'::jsonb)
    INTO v_upcoming_exams
    FROM (
      SELECT sub.subject_name, asmt.title, asmt.date, asmt.start_time, asmt.end_time, asmt.id
        FROM public.assessments asmt
        JOIN public.subjects sub ON sub.id = asmt.subject_id
       WHERE asmt.school_id = v_student.school_id
         AND asmt.class = v_student.class
         AND asmt.date >= current_date
       ORDER BY asmt.date ASC, asmt.start_time ASC NULLS LAST, asmt.id ASC
       LIMIT 20
    ) x;

  SELECT COALESCE(jsonb_agg(
           jsonb_build_object('date', x.date, 'type', x.type, 'message_preview', x.message_preview)
           ORDER BY x.date DESC, x.created_at DESC
         ), '[]'::jsonb)
    INTO v_parent_messages
    FROM (
      SELECT
        pc.date,
        pc.type,
        pc.message_preview,
        pc.created_at
      FROM public.parent_comms pc
      WHERE pc.school_id = v_student.school_id
        AND (
          pc.student_id = v_student.student_id
          OR (
            pc.student_id IS NULL
            AND (pc.class IS NULL OR pc.class = v_student.class)
          )
        )
        AND COALESCE(pc.status, '') <> 'Failed'
      ORDER BY pc.date DESC, pc.created_at DESC
    ) x;

  SELECT COALESCE(jsonb_agg(
           jsonb_build_object(
             'day', tt.day,
             'start_time', tt.start_time,
             'end_time', tt.end_time,
             'subject', tt.subject,
             'room', tt.room
           )
           ORDER BY tt.day, tt.period
         ), '[]'::jsonb)
    INTO v_timetable
    FROM (
      SELECT tt.day, tt.start_time, tt.end_time, tt.subject, tt.room, tt.period
        FROM public.timetable tt
       WHERE tt.school_id = v_student.school_id
         AND tt.class = v_student.class
       ORDER BY tt.day, tt.period
       LIMIT 100
    ) tt;

  SELECT COALESCE(jsonb_agg(
           jsonb_build_object(
             'title', x.title,
             'description', x.description,
             'starts_at', x.starts_at
           )
           ORDER BY x.starts_at ASC, x.id ASC
         ), '[]'::jsonb)
    INTO v_events
    FROM (
      SELECT e.id, e.title, e.description, e.starts_at
        FROM public.parent_portal_events e
       WHERE e.school_id = v_student.school_id
         AND e.is_published = true
         AND e.starts_at >= now() - interval '1 day'
         AND (
           e.student_id = v_student.student_id
           OR (
             e.student_id IS NULL
             AND (e.class IS NULL OR e.class = v_student.class)
           )
         )
       ORDER BY e.starts_at ASC, e.id ASC
       LIMIT 50
    ) x;

  SELECT COALESCE(jsonb_agg(
           jsonb_build_object(
             'id', x.id,
             'start_date', x.start_date,
             'end_date', x.end_date,
             'reason', x.reason,
             'status', x.status,
             'created_at', x.created_at
           )
           ORDER BY x.created_at DESC
         ), '[]'::jsonb)
    INTO v_leave_requests
    FROM (
      SELECT lr.id, lr.start_date, lr.end_date, lr.reason, lr.status, lr.created_at
        FROM public.leave_requests lr
       WHERE lr.student_id = v_sess.student_id
         AND lr.school_id = v_student.school_id
       ORDER BY lr.created_at DESC
    ) x;

  SELECT COALESCE(jsonb_agg(
           jsonb_build_object('id', i.id, 'invoice_number', i.invoice_number, 'due_date', i.due_date, 'status', i.status, 'total_amount', i.total_amount, 'paid_amount', i.paid_amount,
             'items', COALESCE((
               SELECT jsonb_agg(
                 jsonb_build_object('description', x.description, 'amount', x.amount)
                 ORDER BY x.id
               )
               FROM (
                 SELECT it.id, it.description, it.amount
                   FROM public.invoice_items it
                  WHERE it.invoice_id = i.id
                  ORDER BY it.id
               ) x
             ), '[]'::jsonb),
             'payments', COALESCE((
               SELECT jsonb_agg(
                 jsonb_build_object(
                   'payment_date', x.payment_date,
                   'method', x.method,
                   'amount', x.amount
                 )
                 ORDER BY x.payment_date DESC, x.id DESC
               )
               FROM (
                 SELECT p.id, p.payment_date, p.method, p.amount
                   FROM public.payments p
                  WHERE p.invoice_id = i.id
                  ORDER BY p.payment_date DESC, p.id DESC
               ) x
             ), '[]'::jsonb)
           )
           ORDER BY i.id DESC
         ), '[]'::jsonb)
    INTO v_invoices
    FROM (
      SELECT i.*
        FROM public.invoices i
       WHERE i.student_id = v_sess.student_id
         AND i.school_id = v_student.school_id
       ORDER BY i.id DESC
    ) i;

  RETURN jsonb_build_object(
    'ok', true,
    'student', jsonb_strip_nulls(jsonb_build_object('student_id', v_student.student_id, 'name_en', v_student.name_en, 'name_local', v_student.name_local, 'class', v_student.class, 'photo_source_available', (SELECT st.photo_url IS NOT NULL FROM public.students st WHERE st.student_id = v_student.student_id AND st.school_id = v_student.school_id), 'school_name', v_student.school_name)),
    'attendance', v_attendance,
    'grades', v_grades,
    'upcoming_exams', v_upcoming_exams,
    'parent_messages', v_parent_messages,
    'timetable', v_timetable,
    'events', v_events,
    'leave_requests', v_leave_requests,
    'invoices', v_invoices
  );
END
$function$
;


CREATE OR REPLACE FUNCTION public.rpc_parent_submit_leave_request(
  p_session_token text,
  p_start_date date,
  p_end_date date,
  p_reason text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
DECLARE
  v_sess RECORD;
  v_row RECORD;
BEGIN
  SELECT ps.student_id, ps.school_id, s.class
    INTO v_sess
    FROM public.parent_sessions AS ps
    JOIN public.students AS s
      ON s.student_id = ps.student_id
     AND s.school_id = ps.school_id
     AND s.status = 'Active'
    JOIN public.schools AS sc
      ON sc.school_id = s.school_id
     AND sc.status = 'active'
   WHERE ps.session_token = p_session_token
     AND ps.expires_at > now()
   LIMIT 1;

  IF v_sess IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_session');
  END IF;
  IF p_start_date IS NULL OR p_end_date IS NULL OR p_end_date < p_start_date THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_date_range');
  END IF;
  IF p_reason IS NULL OR nullif(trim(p_reason), '') IS NULL OR length(p_reason) > 1000 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_reason');
  END IF;

  UPDATE public.parent_sessions
     SET last_seen_at = now()
   WHERE session_token = p_session_token;

  INSERT INTO public.leave_requests
    (school_id, student_id, class, start_date, end_date, reason)
  VALUES
    (v_sess.school_id, v_sess.student_id, v_sess.class, p_start_date, p_end_date, trim(p_reason))
  RETURNING id, school_id, student_id, start_date, end_date, reason, status, created_at
       INTO v_row;

  RETURN jsonb_build_object(
    'ok', true,
    'request', jsonb_build_object(
      'id', v_row.id,
      'start_date', v_row.start_date,
      'end_date', v_row.end_date,
      'reason', v_row.reason,
      'status', v_row.status,
      'created_at', v_row.created_at
    )
  );
END
$function$;

COMMIT;
