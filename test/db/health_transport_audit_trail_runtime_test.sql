\set ON_ERROR_STOP on
DO $roles$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='anon') THEN CREATE ROLE anon NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='authenticated') THEN CREATE ROLE authenticated NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='service_role') THEN CREATE ROLE service_role NOLOGIN; END IF;
END;
$roles$;

CREATE TABLE public.route_effects (id bigint PRIMARY KEY);

CREATE TABLE public.audit_log (
  id bigserial PRIMARY KEY, ts timestamptz NOT NULL DEFAULT now(),
  source text, actor text, action text, school_id text, payload jsonb,
  correlation_id uuid, idempotency_key text
);

-- Minimal signature-compatible RPC fixtures. The migration must preserve each
-- function while injecting a metadata-only audit write at its stable return point.
CREATE FUNCTION public.rpc_upsert_health_profile(text,text,text,text,text,text,text,text,text,text,text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE v_sess record; p_session_token alias for $1; p_student_id alias for $2;
BEGIN SELECT 'T1'::text AS teacher_id,'S1'::text AS school_id INTO v_sess;
  return jsonb_build_object('ok', true, 'profile', jsonb_build_object('student_id',p_student_id));
END $$;
CREATE FUNCTION public.rpc_add_vaccination(text,text,text,date,text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE v_sess record; v_row record; p_student_id alias for $2;
BEGIN SELECT 'T1'::text AS teacher_id,'S1'::text AS school_id INTO v_sess; SELECT 11::bigint AS id,p_student_id::text AS student_id INTO v_row;
  return jsonb_build_object('ok', true, 'vaccination', jsonb_build_object('id',v_row.id));
END $$;
CREATE FUNCTION public.rpc_delete_vaccination(text,bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE v_sess record; v_row record;
BEGIN SELECT 'T1'::text AS teacher_id,'S1'::text AS school_id INTO v_sess; SELECT $2::bigint AS id,'ST1'::text AS student_id INTO v_row;
  return jsonb_build_object('ok', true);
END $$;
CREATE FUNCTION public.rpc_add_health_visit(text,text,date,text,text,text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE v_sess record; v_row record; p_student_id alias for $2;
BEGIN SELECT 'T1'::text AS teacher_id,'S1'::text AS school_id INTO v_sess; SELECT 12::bigint AS id,p_student_id::text AS student_id INTO v_row;
  return jsonb_build_object('ok', true, 'visit', jsonb_build_object('id',v_row.id));
END $$;
CREATE FUNCTION public.rpc_delete_health_visit(text,bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE v_sess record; v_row record;
BEGIN SELECT 'T1'::text AS teacher_id,'S1'::text AS school_id INTO v_sess; SELECT $2::bigint AS id,'ST1'::text AS student_id INTO v_row;
  return jsonb_build_object('ok', true);
END $$;
CREATE FUNCTION public.rpc_add_route(text,text,text,text,text,text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE v_sess record; v_row record;
BEGIN SELECT 'T1'::text AS teacher_id,'S1'::text AS school_id INTO v_sess; SELECT 21::bigint AS id INTO v_row;
  INSERT INTO public.route_effects(id) VALUES (v_row.id);
  RETURN jsonb_build_object('ok', true, 'route', to_jsonb(v_row));
END $$;
CREATE FUNCTION public.rpc_update_route(text,bigint,text,text,text,text,text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE v_sess record; v_row record;
BEGIN SELECT 'T1'::text AS teacher_id,'S1'::text AS school_id INTO v_sess; SELECT $2::bigint AS id INTO v_row;
  RETURN jsonb_build_object('ok', true, 'route', to_jsonb(v_row));
END $$;
CREATE FUNCTION public.rpc_delete_route(text,bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE v_sess record; v_n int; p_id alias for $2;
BEGIN SELECT 'T1'::text AS teacher_id,'S1'::text AS school_id INTO v_sess; v_n:=1;
  RETURN jsonb_build_object('ok', true);
END $$;
CREATE FUNCTION public.rpc_assign_student_transport(text,text,bigint,text,time without time zone,time without time zone,text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE v_sess record; v_row record; p_student_id alias for $2; p_route_id alias for $3;
BEGIN SELECT 'T1'::text AS teacher_id,'S1'::text AS school_id INTO v_sess; SELECT 31::bigint AS id INTO v_row;
  RETURN jsonb_build_object('ok',true,'assignment',to_jsonb(v_row));
END $$;
CREATE FUNCTION public.rpc_remove_student_transport(text,text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE v_sess record; v_n int; p_student_id alias for $2;
BEGIN SELECT 'T1'::text AS teacher_id,'S1'::text AS school_id INTO v_sess; v_n:=1;
  RETURN jsonb_build_object('ok', true);
END $$;

\ir ../../supabase/migrations/20261231220000_health_transport_audit_trail.sql

SELECT public.rpc_upsert_health_profile('s','ST1',NULL,'private allergy','private condition','private meds',NULL,NULL,NULL,NULL,'private note');
SELECT public.rpc_add_vaccination('s','ST2','private vaccine',current_date,'private vaccine note');
SELECT public.rpc_delete_vaccination('s',11);
SELECT public.rpc_add_health_visit('s','ST3',current_date,'private reason','private treatment','private visit note');
SELECT public.rpc_delete_health_visit('s',12);
SELECT public.rpc_add_route('s','private route','private driver','private phone','private vehicle','private route notes');
SELECT public.rpc_update_route('s',21,'private route 2',NULL,NULL,NULL,'private notes');
SELECT public.rpc_delete_route('s',21);
SELECT public.rpc_assign_student_transport('s','ST4',22,NULL,NULL,NULL,'private assignment notes');
SELECT public.rpc_remove_student_transport('s','ST4');

DO $assert$
DECLARE v_count integer; v_actions text[];
BEGIN
  SELECT count(*), array_agg(action ORDER BY action) INTO v_count,v_actions FROM public.audit_log;
  IF v_count <> 10 THEN RAISE EXCEPTION 'Expected 10 audit events, got %',v_count; END IF;
  IF NOT (v_actions @> ARRAY[
    'health.profile.upsert','health.vaccination.create','health.vaccination.delete',
    'health.visit.create','health.visit.delete','transport.route.create',
    'transport.route.update','transport.route.delete','transport.student.assign',
    'transport.student.remove'
  ]) THEN RAISE EXCEPTION 'Missing expected audit actions: %',v_actions; END IF;
  IF EXISTS (
    SELECT 1 FROM public.audit_log
    WHERE payload::text ILIKE ANY (ARRAY['%private allergy%','%private condition%','%private meds%',
      '%private note%','%private vaccine%','%private reason%','%private treatment%',
      '%private visit note%','%private driver%','%private phone%','%private vehicle%',
      '%private route notes%','%private assignment notes%'])
  ) THEN RAISE EXCEPTION 'Sensitive/free-text data leaked into audit payload'; END IF;
  IF has_function_privilege('public','public.rpc_upsert_health_profile(text,text,text,text,text,text,text,text,text,text,text)','EXECUTE')
     OR has_function_privilege('public','public.rpc_delete_route(text,bigint)','EXECUTE') THEN
    RAISE EXCEPTION 'PUBLIC must not have direct RPC execute';
  END IF;
  IF NOT has_function_privilege('anon','public.rpc_add_health_visit(text,text,date,text,text,text)','EXECUTE')
     OR NOT has_function_privilege('authenticated','public.rpc_remove_student_transport(text,text)','EXECUTE') THEN
    RAISE EXCEPTION 'Existing browser grants were not preserved';
  END IF;
END;
$assert$;

-- Audit failure must abort the RPC statement and roll back its business write.
CREATE FUNCTION public.fail_route_audit() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF NEW.action = 'transport.route.create' THEN
    RAISE EXCEPTION 'simulated audit storage failure';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER fail_route_audit_before_insert
BEFORE INSERT ON public.audit_log
FOR EACH ROW EXECUTE FUNCTION public.fail_route_audit();

DO $rollback$
DECLARE v_failed boolean := false; v_effects integer; v_audits integer;
BEGIN
  BEGIN
    PERFORM public.rpc_add_route('s','route','driver','phone','vehicle','notes');
  EXCEPTION WHEN OTHERS THEN
    v_failed := true;
  END;
  SELECT count(*) INTO v_effects FROM public.route_effects;
  SELECT count(*) INTO v_audits FROM public.audit_log;
  IF NOT v_failed THEN RAISE EXCEPTION 'RPC should fail when audit insert fails'; END IF;
  IF v_effects <> 1 THEN RAISE EXCEPTION 'Business write was not rolled back; route_effects=%',v_effects; END IF;
  IF v_audits <> 10 THEN RAISE EXCEPTION 'Unexpected audit rows after failed RPC: %',v_audits; END IF;
END;
$rollback$;
