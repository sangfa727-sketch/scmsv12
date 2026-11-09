-- Library AI production hardening: exact inventory invariants, tenant-bound checkout FK,
-- serialized copy mutations, safe delete semantics, and consistent RPC responses.

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.library_books'::regclass AND conname='library_books_total_copies_positive') THEN
    ALTER TABLE public.library_books
      ADD CONSTRAINT library_books_total_copies_positive CHECK (total_copies BETWEEN 1 AND 10000);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.library_books'::regclass AND conname='library_books_available_copies_bounds') THEN
    ALTER TABLE public.library_books
      ADD CONSTRAINT library_books_available_copies_bounds CHECK (available_copies >= 0 AND available_copies <= total_copies);
  END IF;
END $$;

CREATE UNIQUE INDEX IF NOT EXISTS library_books_school_id_id_key
  ON public.library_books (school_id, id);

CREATE INDEX IF NOT EXISTS idx_library_books_school_title_normalized
  ON public.library_books (school_id, (lower(regexp_replace(btrim(title), '[[:space:]]+', ' ', 'g'))));

CREATE INDEX IF NOT EXISTS idx_library_checkouts_school_book_returned
  ON public.library_checkouts (school_id, book_id, returned_date);

ALTER TABLE public.library_checkouts
  DROP CONSTRAINT IF EXISTS library_checkouts_book_id_fkey;

ALTER TABLE public.library_checkouts
  ADD CONSTRAINT library_checkouts_school_book_fkey
  FOREIGN KEY (school_id, book_id)
  REFERENCES public.library_books (school_id, id)
  ON DELETE RESTRICT;

CREATE OR REPLACE FUNCTION public.rpc_add_book(
  p_session_token text,
  p_title text,
  p_author text DEFAULT NULL::text,
  p_isbn text DEFAULT NULL::text,
  p_category text DEFAULT NULL::text,
  p_total_copies integer DEFAULT 1,
  p_notes text DEFAULT NULL::text
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_sess record;
  v_row record;
  v_title_norm text;
  v_existing_id bigint;
  v_copies integer := COALESCE(p_total_copies, 1);
BEGIN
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
   LIMIT 1;

  IF v_sess.teacher_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_session');
  END IF;
  IF NOT private.web_has_permission(p_session_token, 'library.manage') THEN
    RETURN jsonb_build_object('ok', false, 'error', 'permission_denied');
  END IF;
  IF p_title IS NULL OR btrim(p_title) = '' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'title_required');
  END IF;
  IF v_copies < 1 OR v_copies > 10000 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_total_copies');
  END IF;

  v_title_norm := lower(regexp_replace(btrim(p_title), '[[:space:]]+', ' ', 'g'));
  PERFORM pg_advisory_xact_lock(hashtextextended(v_sess.school_id || ':' || v_title_norm, 0));

  SELECT b.id INTO v_existing_id
    FROM public.library_books b
   WHERE b.school_id = v_sess.school_id
     AND lower(regexp_replace(btrim(b.title), '[[:space:]]+', ' ', 'g')) = v_title_norm
   ORDER BY b.id
   LIMIT 1;

  IF v_existing_id IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'duplicate_title', 'existing_book_id', v_existing_id);
  END IF;

  INSERT INTO public.library_books
    (school_id, title, author, isbn, category, total_copies, available_copies, notes)
  VALUES
    (v_sess.school_id, btrim(p_title), nullif(btrim(p_author), ''), nullif(btrim(p_isbn), ''),
     nullif(btrim(p_category), ''), v_copies, v_copies, nullif(btrim(p_notes), ''))
  RETURNING * INTO v_row;

  RETURN jsonb_build_object('ok', true, 'book', to_jsonb(v_row));
END
$function$;

CREATE OR REPLACE FUNCTION public.rpc_update_book(
  p_session_token text,
  p_id bigint,
  p_title text DEFAULT NULL::text,
  p_author text DEFAULT NULL::text,
  p_isbn text DEFAULT NULL::text,
  p_category text DEFAULT NULL::text,
  p_total_copies integer DEFAULT NULL::integer,
  p_notes text DEFAULT NULL::text
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_sess record;
  v_book record;
  v_row record;
  v_checked_out integer;
  v_total integer;
  v_title_norm text;
  v_existing_id bigint;
BEGIN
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
   LIMIT 1;

  IF v_sess.teacher_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_session');
  END IF;
  IF NOT private.web_has_permission(p_session_token, 'library.manage') THEN
    RETURN jsonb_build_object('ok', false, 'error', 'permission_denied');
  END IF;
  IF p_total_copies IS NOT NULL AND (p_total_copies < 1 OR p_total_copies > 10000) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_total_copies');
  END IF;

  SELECT b.* INTO v_book
    FROM public.library_books b
   WHERE b.id = p_id AND b.school_id = v_sess.school_id
   FOR UPDATE;

  IF v_book.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'not_found');
  END IF;

  SELECT count(*)::integer INTO v_checked_out
    FROM public.library_checkouts c
   WHERE c.school_id = v_sess.school_id
     AND c.book_id = p_id
     AND c.returned_date IS NULL;

  v_total := COALESCE(p_total_copies, v_book.total_copies);
  IF v_total < v_checked_out THEN
    RETURN jsonb_build_object('ok', false, 'error', 'copies_below_active_checkouts',
      'active_checkouts', v_checked_out, 'requested_total_copies', v_total);
  END IF;

  IF p_title IS NOT NULL AND btrim(p_title) <> '' THEN
    v_title_norm := lower(regexp_replace(btrim(p_title), '[[:space:]]+', ' ', 'g'));
    PERFORM pg_advisory_xact_lock(hashtextextended(v_sess.school_id || ':' || v_title_norm, 0));
    SELECT b.id INTO v_existing_id
      FROM public.library_books b
     WHERE b.school_id = v_sess.school_id
       AND b.id <> p_id
       AND lower(regexp_replace(btrim(b.title), '[[:space:]]+', ' ', 'g')) = v_title_norm
     ORDER BY b.id
     LIMIT 1;
    IF v_existing_id IS NOT NULL THEN
      RETURN jsonb_build_object('ok', false, 'error', 'duplicate_title', 'existing_book_id', v_existing_id);
    END IF;
  END IF;

  UPDATE public.library_books SET
    title = COALESCE(nullif(btrim(p_title), ''), title),
    author = CASE WHEN p_author IS NULL THEN author ELSE nullif(btrim(p_author), '') END,
    isbn = CASE WHEN p_isbn IS NULL THEN isbn ELSE nullif(btrim(p_isbn), '') END,
    category = CASE WHEN p_category IS NULL THEN category ELSE nullif(btrim(p_category), '') END,
    total_copies = v_total,
    available_copies = v_total - v_checked_out,
    notes = CASE WHEN p_notes IS NULL THEN notes ELSE nullif(btrim(p_notes), '') END
  WHERE id = p_id AND school_id = v_sess.school_id
  RETURNING * INTO v_row;

  RETURN jsonb_build_object('ok', true, 'book', to_jsonb(v_row));
END
$function$;

CREATE OR REPLACE FUNCTION public.rpc_delete_book(
  p_session_token text,
  p_id bigint
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_sess record;
  v_book record;
  v_active integer;
  v_history integer;
BEGIN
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
   LIMIT 1;

  IF v_sess.teacher_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_session');
  END IF;
  IF NOT private.web_has_permission(p_session_token, 'library.manage') THEN
    RETURN jsonb_build_object('ok', false, 'error', 'permission_denied');
  END IF;

  SELECT b.* INTO v_book
    FROM public.library_books b
   WHERE b.id = p_id AND b.school_id = v_sess.school_id
   FOR UPDATE;

  IF v_book.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'not_found');
  END IF;

  SELECT count(*)::integer,
         count(*) FILTER (WHERE c.returned_date IS NULL)::integer
    INTO v_history, v_active
    FROM public.library_checkouts c
   WHERE c.school_id = v_sess.school_id AND c.book_id = p_id;

  IF v_active > 0 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'has_active_checkouts', 'active_checkouts', v_active);
  END IF;
  IF v_history > 0 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'has_checkout_history', 'checkout_records', v_history);
  END IF;

  DELETE FROM public.library_books
   WHERE id = p_id AND school_id = v_sess.school_id;

  RETURN jsonb_build_object('ok', true, 'deleted_id', p_id);
END
$function$;

CREATE OR REPLACE FUNCTION public.rpc_checkout_book(
  p_session_token text,
  p_book_id bigint,
  p_student_id text,
  p_due_date date DEFAULT NULL::date,
  p_notes text DEFAULT NULL::text
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_sess record;
  v_book record;
  v_student record;
  v_row record;
BEGIN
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
   LIMIT 1;

  IF v_sess.teacher_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_session');
  END IF;
  IF NOT private.web_has_permission(p_session_token, 'library.manage') THEN
    RETURN jsonb_build_object('ok', false, 'error', 'permission_denied');
  END IF;

  SELECT b.* INTO v_book
    FROM public.library_books b
   WHERE b.id = p_book_id AND b.school_id = v_sess.school_id
   FOR UPDATE;

  IF v_book.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'book_not_found');
  END IF;

  SELECT s.* INTO v_student
    FROM public.students s
   WHERE s.student_id = p_student_id AND s.school_id = v_sess.school_id
   LIMIT 1;

  IF v_student.student_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'student_not_found');
  END IF;
  IF lower(coalesce(v_student.status, 'active')) <> 'active' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'student_not_active');
  END IF;
  IF v_book.available_copies <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'no_copies_available');
  END IF;

  INSERT INTO public.library_checkouts
    (school_id, book_id, student_id, due_date, notes, created_by)
  VALUES
    (v_sess.school_id, p_book_id, p_student_id, p_due_date, nullif(btrim(p_notes), ''), v_sess.teacher_id)
  RETURNING * INTO v_row;

  UPDATE public.library_books
     SET available_copies = available_copies - 1
   WHERE id = p_book_id AND school_id = v_sess.school_id AND available_copies > 0;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'library_inventory_decrement_failed';
  END IF;

  RETURN jsonb_build_object('ok', true, 'checkout', to_jsonb(v_row));
END
$function$;

CREATE OR REPLACE FUNCTION public.rpc_return_book(
  p_session_token text,
  p_checkout_id bigint
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_sess record;
  v_checkout record;
  v_book record;
  v_returned record;
BEGIN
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
   LIMIT 1;

  IF v_sess.teacher_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_session');
  END IF;
  IF NOT private.web_has_permission(p_session_token, 'library.manage') THEN
    RETURN jsonb_build_object('ok', false, 'error', 'permission_denied');
  END IF;

  SELECT c.* INTO v_checkout
    FROM public.library_checkouts c
   WHERE c.id = p_checkout_id AND c.school_id = v_sess.school_id;

  IF v_checkout.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'not_found');
  END IF;
  IF v_checkout.returned_date IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'already_returned');
  END IF;

  SELECT b.* INTO v_book
    FROM public.library_books b
   WHERE b.id = v_checkout.book_id AND b.school_id = v_sess.school_id
   FOR UPDATE;

  IF v_book.id IS NULL THEN
    RAISE EXCEPTION 'library_checkout_book_scope_integrity_error';
  END IF;

  UPDATE public.library_checkouts
     SET returned_date = current_date
   WHERE id = p_checkout_id
     AND school_id = v_sess.school_id
     AND returned_date IS NULL
  RETURNING * INTO v_returned;

  IF v_returned.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'already_returned');
  END IF;

  UPDATE public.library_books
     SET available_copies = available_copies + 1
   WHERE id = v_book.id
     AND school_id = v_sess.school_id
     AND available_copies < total_copies;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'library_inventory_return_invariant_failed';
  END IF;

  RETURN jsonb_build_object('ok', true, 'checkout', to_jsonb(v_returned));
END
$function$;

CREATE OR REPLACE FUNCTION public.rpc_get_books(
  p_session_token text
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_sess record;
  v_rows jsonb;
BEGIN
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
   LIMIT 1;

  IF v_sess.teacher_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_session');
  END IF;
  IF NOT private.web_has_permission(p_session_token, 'library.view') THEN
    RETURN jsonb_build_object('ok', false, 'error', 'permission_denied');
  END IF;

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
      'id', b.id, 'title', b.title, 'author', b.author, 'isbn', b.isbn,
      'category', b.category, 'total_copies', b.total_copies,
      'available_copies', b.available_copies, 'notes', b.notes,
      'checked_out_count', COALESCE(co.n, 0)
    ) ORDER BY b.title, b.id), '[]'::jsonb)
    INTO v_rows
    FROM public.library_books b
    LEFT JOIN (
      SELECT c.school_id, c.book_id, count(*)::integer n
        FROM public.library_checkouts c
       WHERE c.school_id = v_sess.school_id AND c.returned_date IS NULL
       GROUP BY c.school_id, c.book_id
    ) co ON co.school_id = b.school_id AND co.book_id = b.id
   WHERE b.school_id = v_sess.school_id;

  RETURN jsonb_build_object('ok', true, 'rows', v_rows);
END
$function$;

CREATE OR REPLACE FUNCTION public.rpc_get_book_checkouts(
  p_session_token text,
  p_book_id bigint
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_sess record;
  v_rows jsonb;
BEGIN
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
   LIMIT 1;

  IF v_sess.teacher_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_session');
  END IF;
  IF NOT private.web_has_permission(p_session_token, 'library.view') THEN
    RETURN jsonb_build_object('ok', false, 'error', 'permission_denied');
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.library_books b
     WHERE b.id = p_book_id AND b.school_id = v_sess.school_id
  ) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'book_not_found');
  END IF;

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
      'id', c.id, 'student_id', c.student_id, 'student_name', st.name_en,
      'checked_out_date', c.checked_out_date, 'due_date', c.due_date,
      'returned_date', c.returned_date, 'notes', c.notes
    ) ORDER BY c.checked_out_date DESC, c.id DESC), '[]'::jsonb)
    INTO v_rows
    FROM public.library_checkouts c
    JOIN public.students st
      ON st.student_id = c.student_id
     AND st.school_id = c.school_id
   WHERE c.book_id = p_book_id AND c.school_id = v_sess.school_id;

  RETURN jsonb_build_object('ok', true, 'rows', v_rows);
END
$function$;

CREATE OR REPLACE FUNCTION public.rpc_get_student_checkouts(
  p_session_token text,
  p_student_id text
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_sess record;
  v_rows jsonb;
BEGIN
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
   LIMIT 1;

  IF v_sess.teacher_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_session');
  END IF;
  IF NOT private.web_has_student_permission(p_session_token, 'students.view', p_student_id) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'permission_denied');
  END IF;

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
      'id', c.id, 'book_id', c.book_id, 'title', b.title,
      'checked_out_date', c.checked_out_date, 'due_date', c.due_date,
      'returned_date', c.returned_date
    ) ORDER BY c.checked_out_date DESC, c.id DESC), '[]'::jsonb)
    INTO v_rows
    FROM public.library_checkouts c
    JOIN public.library_books b
      ON b.id = c.book_id
     AND b.school_id = c.school_id
   WHERE c.student_id = p_student_id AND c.school_id = v_sess.school_id;

  RETURN jsonb_build_object('ok', true, 'rows', v_rows);
END
$function$;
