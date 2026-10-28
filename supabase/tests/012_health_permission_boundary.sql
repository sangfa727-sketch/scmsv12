-- Run against a database with the Health permission migration applied.
-- These are fail-fast regression assertions; no production records are read or changed.
do $$
declare
  v_definition text;
  v_key_count integer;
  v_role_count integer;
  v_rpc_count integer;
begin
  select count(*) into v_key_count
    from public.permission_definitions
   where permission_key in ('health.view', 'health.edit')
     and category = 'health'
     and scope_type = 'class'
     and is_sensitive = true
     and is_active = true;
  if v_key_count <> 2 then
    raise exception 'Health permission definitions must both be active, sensitive, class-scoped';
  end if;

  select count(*) into v_role_count
    from public.role_permissions rp
    join public.permission_definitions pd using (permission_key)
   where rp.permission_key in ('health.view', 'health.edit')
     and pd.is_active = true;
  if v_role_count < 2 then
    raise exception 'Health permission role matrix is missing';
  end if;

  select pg_get_functiondef('private.web_has_health_student_permission(text,text,text)'::regprocedure)
    into v_definition;
  if v_definition not ilike '%p_student_id%'
     or v_definition not ilike '%v_sess.school_id%'
     or v_definition not ilike '%teacher_class_assignments%'
     or v_definition not ilike '%teacher_permissions%'
     or v_definition not ilike '%health.view%'
     or v_definition not ilike '%health.edit%' then
    raise exception 'Health authorization helper is missing student, tenant, class, or override checks';
  end if;

  select count(*) into v_rpc_count
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public'
     and p.proname in (
       'rpc_get_health_profile', 'rpc_upsert_health_profile',
       'rpc_add_health_visit', 'rpc_add_vaccination',
       'rpc_delete_health_visit', 'rpc_delete_vaccination'
     )
     and pg_get_functiondef(p.oid) ilike '%web_has_health_student_permission%';
  if v_rpc_count <> 6 then
    raise exception 'All six Health RPCs must use the dedicated authorization helper; found %', v_rpc_count;
  end if;

  select pg_get_functiondef('public.rpc_upsert_health_profile(text,text,text,text,text,text,text,text,text,text,text)'::regprocedure)
    into v_definition;
  if v_definition not ilike '%where public.student_health_profiles.school_id = excluded.school_id%'
     or v_definition not ilike '%school_scope_conflict%' then
    raise exception 'Health profile upsert must reject cross-school student_id conflicts';
  end if;

  select pg_get_functiondef('public.rpc_add_health_visit(text,text,date,text,text,text)'::regprocedure)
    into v_definition;
  if v_definition not ilike '%health_visits%teacher_id%'
     or v_definition ilike '%health_visits%created_by%' then
    raise exception 'Health visit insert must use the live health_visits.teacher_id actor column';
  end if;

  -- Anon clients may call only the session-bound public RPCs; the internal
  -- authorization helper must remain unavailable to browser roles.
  if has_function_privilege('anon', 'private.web_has_health_student_permission(text,text,text)', 'EXECUTE') then
    raise exception 'anon must not execute the internal Health authorization helper';
  end if;
  if has_function_privilege('authenticated', 'private.web_has_health_student_permission(text,text,text)', 'EXECUTE') then
    raise exception 'authenticated must not execute the internal Health authorization helper';
  end if;
end;
$$;
