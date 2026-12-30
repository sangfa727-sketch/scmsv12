-- Add metadata-only audit events to Health and Transport mutations.
-- No medical free text, contact details, route notes, or driver details are copied.
-- Function bodies are patched at stable return anchors so existing validation,
-- authorization, return shapes, and RPC signatures remain unchanged.
BEGIN;

DO $audit_patch$
DECLARE
  r record;
  v_def text;
  v_count integer;
BEGIN
  FOR r IN
    SELECT * FROM (VALUES
      ('public.rpc_upsert_health_profile(text,text,text,text,text,text,text,text,text,text,text)',
       '  return jsonb_build_object(''ok'', true, ''profile'', jsonb_build_object(',
       '  INSERT INTO public.audit_log(source, actor, action, school_id, payload) VALUES (''web'', v_sess.teacher_id, ''health.profile.upsert'', v_sess.school_id, jsonb_build_object(''student_id'', p_student_id));' || E'\n'),
      ('public.rpc_add_vaccination(text,text,text,date,text)',
       '  return jsonb_build_object(''ok'', true, ''vaccination'', jsonb_build_object(',
       '  INSERT INTO public.audit_log(source, actor, action, school_id, payload) VALUES (''web'', v_sess.teacher_id, ''health.vaccination.create'', v_sess.school_id, jsonb_build_object(''vaccination_id'', v_row.id, ''student_id'', v_row.student_id));' || E'\n'),
      ('public.rpc_delete_vaccination(text,bigint)',
       '  return jsonb_build_object(''ok'', true);',
       '  INSERT INTO public.audit_log(source, actor, action, school_id, payload) VALUES (''web'', v_sess.teacher_id, ''health.vaccination.delete'', v_sess.school_id, jsonb_build_object(''vaccination_id'', v_row.id, ''student_id'', v_row.student_id));' || E'\n'),
      ('public.rpc_add_health_visit(text,text,date,text,text,text)',
       '  return jsonb_build_object(''ok'', true, ''visit'', jsonb_build_object(',
       '  INSERT INTO public.audit_log(source, actor, action, school_id, payload) VALUES (''web'', v_sess.teacher_id, ''health.visit.create'', v_sess.school_id, jsonb_build_object(''visit_id'', v_row.id, ''student_id'', v_row.student_id));' || E'\n'),
      ('public.rpc_delete_health_visit(text,bigint)',
       '  return jsonb_build_object(''ok'', true);',
       '  INSERT INTO public.audit_log(source, actor, action, school_id, payload) VALUES (''web'', v_sess.teacher_id, ''health.visit.delete'', v_sess.school_id, jsonb_build_object(''visit_id'', v_row.id, ''student_id'', v_row.student_id));' || E'\n'),
      ('public.rpc_add_route(text,text,text,text,text,text)',
       '  RETURN jsonb_build_object(''ok'', true, ''route'', to_jsonb(v_row));',
       '  INSERT INTO public.audit_log(source, actor, action, school_id, payload) VALUES (''web'', v_sess.teacher_id, ''transport.route.create'', v_sess.school_id, jsonb_build_object(''route_id'', v_row.id));' || E'\n'),
      ('public.rpc_update_route(text,bigint,text,text,text,text,text)',
       '  RETURN jsonb_build_object(''ok'', true, ''route'', to_jsonb(v_row));',
       '  INSERT INTO public.audit_log(source, actor, action, school_id, payload) VALUES (''web'', v_sess.teacher_id, ''transport.route.update'', v_sess.school_id, jsonb_build_object(''route_id'', v_row.id));' || E'\n'),
      ('public.rpc_delete_route(text,bigint)',
       '  RETURN jsonb_build_object(''ok'', true);',
       '  INSERT INTO public.audit_log(source, actor, action, school_id, payload) VALUES (''web'', v_sess.teacher_id, ''transport.route.delete'', v_sess.school_id, jsonb_build_object(''route_id'', p_id));' || E'\n'),
      ('public.rpc_assign_student_transport(text,text,bigint,text,time without time zone,time without time zone,text)',
       'RETURN jsonb_build_object(''ok'',true,''assignment'',to_jsonb(v_row));',
       'INSERT INTO public.audit_log(source, actor, action, school_id, payload) VALUES (''web'', v_sess.teacher_id, ''transport.student.assign'', v_sess.school_id, jsonb_build_object(''student_id'', p_student_id, ''route_id'', p_route_id)); '),
      ('public.rpc_remove_student_transport(text,text)',
       '  RETURN jsonb_build_object(''ok'', true);',
       '  INSERT INTO public.audit_log(source, actor, action, school_id, payload) VALUES (''web'', v_sess.teacher_id, ''transport.student.remove'', v_sess.school_id, jsonb_build_object(''student_id'', p_student_id));' || E'\n')
    ) AS patches(signature, anchor, injection)
  LOOP
    v_def := pg_get_functiondef(to_regprocedure(r.signature));
    IF v_def IS NULL THEN
      RAISE EXCEPTION 'Required RPC missing: %', r.signature;
    END IF;
    v_count := (length(v_def) - length(replace(v_def, r.anchor, ''))) / length(r.anchor);
    IF v_count <> 1 THEN
      RAISE EXCEPTION 'Expected exactly one patch anchor in %, found %', r.signature, v_count;
    END IF;
    v_def := replace(v_def, r.anchor, r.injection || r.anchor);
    EXECUTE v_def;
  END LOOP;
END;
$audit_patch$;

-- Keep the existing browser RPC execution boundary; explicitly deny PUBLIC.
REVOKE ALL ON FUNCTION public.rpc_upsert_health_profile(text,text,text,text,text,text,text,text,text,text,text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.rpc_add_vaccination(text,text,text,date,text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.rpc_delete_vaccination(text,bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.rpc_add_health_visit(text,text,date,text,text,text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.rpc_delete_health_visit(text,bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.rpc_add_route(text,text,text,text,text,text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.rpc_update_route(text,bigint,text,text,text,text,text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.rpc_delete_route(text,bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.rpc_assign_student_transport(text,text,bigint,text,time without time zone,time without time zone,text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.rpc_remove_student_transport(text,text) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION public.rpc_upsert_health_profile(text,text,text,text,text,text,text,text,text,text,text) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.rpc_add_vaccination(text,text,text,date,text) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.rpc_delete_vaccination(text,bigint) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.rpc_add_health_visit(text,text,date,text,text,text) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.rpc_delete_health_visit(text,bigint) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.rpc_add_route(text,text,text,text,text,text) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.rpc_update_route(text,bigint,text,text,text,text,text) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.rpc_delete_route(text,bigint) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.rpc_assign_student_transport(text,text,bigint,text,time without time zone,time without time zone,text) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.rpc_remove_student_transport(text,text) TO anon, authenticated, service_role;

COMMIT;
