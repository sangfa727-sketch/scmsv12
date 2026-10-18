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
-- 5. Review CDN and browser cache behavior before rollout. Bucket privacy changes
--    are not a guarantee that an already-cached public response disappears immediately.
--    Purge CDN cache if the plan supports it; otherwise delay the rollout until the
--    applicable cache lifetime has elapsed and verify anonymous fetches from outside
--    the application. Browser-downloaded/cached copies cannot be remotely recalled.
--
-- This script does not deploy functions, rewrite photo_url values, or delete objects.
-- Uploads still store canonical /object/public/... URLs as identifiers; the trusted
-- authorization RPCs extract paths and the Edge Functions issue signed URLs.
-- Making the bucket private denies new origin reads through public URLs, but cached
-- CDN/browser copies may remain available until invalidated or expired. Do not treat
-- this script as immediate revocation of every previously exposed copy.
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

-- Fail closed unless each browser-visible SELECT policy has a single explicit
-- bucket_id equality predicate for one named bucket other than student-photos.
-- This deliberately rejects complex predicates (OR/AND/NOT, array membership,
-- inequality, IS NULL, etc.) for manual review rather than guessing their scope.
-- A bucket_id reference alone is NOT proof that a policy excludes student-photos.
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
         OR qual !~* $bucket_eq$^[[:space:]()]*(bucket_id[[:space:]]*=[[:space:]]*'[^']+'(::text)?)[[:space:]()]*$bucket_eq$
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
       AND (
         qual IS NULL
         OR qual ILIKE '%student-photos%'
         OR qual !~* $bucket_eq$^[[:space:]()]*(bucket_id[[:space:]]*=[[:space:]]*'[^']+'(::text)?)[[:space:]()]*$bucket_eq$
  ) THEN
    RAISE EXCEPTION 'Potential broad browser Storage read policy remains after rollout';
  END IF;
END
$private_student_photo_postflight$;

COMMIT;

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
       AND (
         qual IS NULL
         OR qual ILIKE '%student-photos%'
         OR qual !~* $bucket_eq$^[[:space:]()]*(bucket_id[[:space:]]*=[[:space:]]*'[^']+'(::text)?)[[:space:]()]*$bucket_eq$
       )
  ) THEN
    RAISE EXCEPTION 'Potential broad browser Storage read policy remains after rollout';
  END IF;
END
$private_student_photo_postflight$;

COMMIT;

       )
  ) THEN
    RAISE EXCEPTION 'Potential broad browser Storage read policy remains after rollout';
  END IF;
END
$private_student_photo_postflight$;

COMMIT;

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
