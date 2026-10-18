-- MANUAL ROLLOUT ONLY. Do not place this file in supabase/migrations.
-- This closes anonymous direct reads of student and applicant photos by making
-- the shared student-photos bucket private and removing its public-read policy.
--
-- DO NOT RUN until all gates below have been verified:
-- 1. Production migration-ledger reconciliation and rollout plan are reviewed.
-- 2. student-photo-signed-urls and admission-photo-signed-urls Edge Functions are
--    ACTIVE and their live code has been checked against the reviewed repository code.
-- 3. Staff Student CRUD/photo flows, Parent Portal photo flow, and Admissions
--    photo flow pass end-to-end checks with valid and invalid sessions.
-- 4. Frontend callers use only the signed-URL endpoints for displaying photos.
-- 5. The operator accepts that previously downloaded/cached copies cannot be recalled.
--
-- This script does not deploy functions, rewrite photo_url values, or delete objects.
-- Uploads still store canonical /object/public/... URLs as identifiers; the trusted
-- authorization RPCs extract paths and the Edge Functions issue signed URLs.
-- A private bucket makes those old URLs stop serving new unauthenticated requests.
--
-- Rollback is intentionally not automated: restoring public access would re-expose
-- student/applicant images. Reassess privacy impact before any rollback.
BEGIN;

DO $private_student_photo_preflight$
DECLARE
  v_public_bucket boolean;
BEGIN
  IF to_regclass('storage.buckets') IS NULL OR to_regclass('storage.objects') IS NULL THEN
    RAISE EXCEPTION 'Supabase Storage tables are unavailable; stop rollout';
  END IF;

  SELECT b.public INTO v_public_bucket
    FROM storage.buckets b
   WHERE b.id = 'student-photos'
   LIMIT 1;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'student-photos bucket is missing; stop rollout';
  END IF;

  IF to_regprocedure('public.rpc_authorize_student_photo_read(text,text)') IS NULL
     OR to_regprocedure('public.rpc_authorize_admission_photo_read(text,bigint)') IS NULL THEN
    RAISE EXCEPTION 'Student/Admission photo authorization RPC is missing; stop rollout';
  END IF;

  IF NOT has_function_privilege('service_role',
      'public.rpc_authorize_student_photo_read(text,text)', 'EXECUTE')
     OR NOT has_function_privilege('service_role',
      'public.rpc_authorize_admission_photo_read(text,bigint)', 'EXECUTE') THEN
    RAISE EXCEPTION 'service_role cannot execute photo authorization RPCs; stop rollout';
  END IF;

  IF has_function_privilege('anon',
      'public.rpc_authorize_student_photo_read(text,text)', 'EXECUTE')
     OR has_function_privilege('authenticated',
      'public.rpc_authorize_student_photo_read(text,text)', 'EXECUTE')
     OR has_function_privilege('anon',
      'public.rpc_authorize_admission_photo_read(text,bigint)', 'EXECUTE')
     OR has_function_privilege('authenticated',
      'public.rpc_authorize_admission_photo_read(text,bigint)', 'EXECUTE') THEN
    RAISE EXCEPTION 'Photo authorization RPC is directly exposed to browser roles; stop rollout';
  END IF;
END
$private_student_photo_preflight$;

DROP POLICY IF EXISTS "public read student photos" ON storage.objects;

-- Fail closed if another broad browser SELECT policy could still authorize
-- student-photos objects. The known school-assets-only public policy is allowed.
DO $private_student_photo_policy_check$
DECLARE
  v_policy record;
BEGIN
  FOR v_policy IN
    SELECT policyname, qual
      FROM pg_policies
     WHERE schemaname = 'storage'
       AND tablename = 'objects'
       AND cmd = 'SELECT'
       AND roles && ARRAY['public', 'anon', 'authenticated']::name[]
       AND (
         qual IS NULL
         OR qual ILIKE '%student-photos%'
         OR qual !~* 'bucket_id'
       )
  LOOP
    RAISE EXCEPTION 'Potential broad browser Storage read policy remains: % (%). Review manually before rollout',
      v_policy.policyname, coalesce(v_policy.qual, '<no predicate>');
  END LOOP;
END
$private_student_photo_policy_check$;

UPDATE storage.buckets
   SET public = false
 WHERE id = 'student-photos';

DO $private_student_photo_postflight$
BEGIN
  IF EXISTS (
    SELECT 1 FROM storage.buckets
     WHERE id = 'student-photos' AND public IS DISTINCT FROM false
  ) THEN
    RAISE EXCEPTION 'student-photos bucket is still public after rollout';
  END IF;

  IF EXISTS (
    SELECT 1
      FROM pg_policies
     WHERE schemaname = 'storage'
       AND tablename = 'objects'
       AND cmd = 'SELECT'
       AND roles && ARRAY['public', 'anon', 'authenticated']::name[]
       AND (qual IS NULL OR qual ILIKE '%student-photos%' OR qual !~* 'bucket_id')
  ) THEN
    RAISE EXCEPTION 'Potential broad browser Storage read policy remains after rollout';
  END IF;
END
$private_student_photo_postflight$;

COMMIT;
