-- Targeted repair for pgtap diagnostic views exposed to browser roles in Production.
-- Keep the extension-owned objects intact; only change their grants.
-- Do not alter schema-wide default privileges or application RPC grants.
BEGIN;

DO $revoke_pgtap_diagnostic_view_client_grants$
BEGIN
  IF to_regclass('public.pg_all_foreign_keys') IS NOT NULL THEN
    EXECUTE 'REVOKE ALL PRIVILEGES ON TABLE public.pg_all_foreign_keys FROM PUBLIC, anon, authenticated';
    EXECUTE 'GRANT SELECT ON TABLE public.pg_all_foreign_keys TO service_role';
  END IF;

  IF to_regclass('public.tap_funky') IS NOT NULL THEN
    EXECUTE 'REVOKE ALL PRIVILEGES ON TABLE public.tap_funky FROM PUBLIC, anon, authenticated';
    EXECUTE 'GRANT SELECT ON TABLE public.tap_funky TO service_role';
  END IF;
END
$revoke_pgtap_diagnostic_view_client_grants$;

COMMIT;
