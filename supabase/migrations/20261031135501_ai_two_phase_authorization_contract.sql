-- SCMS v12 AI two-phase authorization contract.
-- Sandbox candidate only. Do not deploy to Production Core until isolated SQL tests,
-- n8n runtime E2E, CI Green, and explicit merge/deploy approval.
--
-- Compatibility design:
--   * Keep the existing 7-argument RPC as preflight only.
--   * Add a 10-argument overload with REQUIRED proof fields for execution.
--   * No defaults on the final two arguments, so PostgREST can resolve each phase
--     by the exact request shape without an ambiguous overload.
--   * A caller-supplied p_confirmed boolean alone can never authorize execution.

-- A consumed confirmation may authorize at most one execution attempt.
alter table public.ai_confirmation_pending
  add column if not exists execution_authorized_at timestamptz,
  add column if not exists execution_idempotency_key text;

create or replace function public.rpc_ai_execution_authorize(
  p_session_token text,
  p_action text,
  p_rpc text,
  p_permission_key text,
  p_class_name text default null,
  p_subject_id bigint default null,
  p_confirmed boolean default false
) returns jsonb
language plpgsql
security definer
set search_path = public, private, extensions, pg_temp
as $function$
declare
  v_sess record;
  v_contract record;
  v_permission record;
  v_session_id text;
begin
  if nullif(trim(p_session_token),'') is null
     or nullif(trim(p_action),'') is null
     or nullif(trim(p_rpc),'') is null
     or nullif(trim(p_permission_key),'') is null then
    return jsonb_build_object('ok',false,'error','invalid_execution_contract');
  end if;

  select s.teacher_id,s.school_id,s.role
    into v_sess
    from public.app_web_sessions s
    join public.teachers t
      on t.teacher_id=s.teacher_id
     and t.school_id=s.school_id
     and t.role=s.role
   where s.session_token=p_session_token
     and s.expires_at>now()
     and t.status='active'
   limit 1;

  if not found then
    return jsonb_build_object('ok',false,'error','invalid_session');
  end if;

  v_session_id := encode(digest(p_session_token,'sha256'),'hex');
  if p_action !~ '^[a-z0-9_]+$'
     or p_rpc !~ '^rpc_[a-z0-9_]+$'
     or p_rpc in (
       'rpc_ai_confirmation_create','rpc_ai_confirmation_consume','rpc_ai_confirmation_cancel',
       'rpc_web_session_verify','rpc_teacher_login','rpc_teacher_web_login',
       'rpc_app_login_bind','rpc_app_session_poll','rpc_teacher_card_login_start','rpc_qr_resolve'
     ) then
    return jsonb_build_object('ok',false,'error','internal_or_invalid_rpc');
  end if;

  select action,rpc,risk,confirmation_required,permission_key,scope_type,classification
    into v_contract
    from private.ai_action_execution_registry
   where action=p_action
     and rpc=p_rpc
     and active=true
   limit 1;

  if not found then
    return jsonb_build_object('ok',false,'error','action_not_allowed');
  end if;

  if v_contract.classification = 'multi_action_denied' then
    return jsonb_build_object('ok',false,'error','multi_action_denied',
      'message','This multi-action control cannot be exposed as a single AI business action.');
  end if;

  if v_contract.permission_key is null or v_contract.scope_type is null then
    return jsonb_build_object('ok',false,'error','action_permission_unmapped',
      'message','This AI action has no proven server-side permission mapping and is fail-closed.');
  end if;

  if p_permission_key <> v_contract.permission_key then
    return jsonb_build_object('ok',false,'error','permission_binding_mismatch');
  end if;

  select permission_key,scope_type,is_active
    into v_permission
    from public.permission_definitions
   where permission_key=v_contract.permission_key
     and is_active=true
   limit 1;

  if not found or v_permission.scope_type <> v_contract.scope_type then
    return jsonb_build_object('ok',false,'error','permission_contract_invalid');
  end if;

  if v_contract.scope_type='global'
     and (nullif(trim(p_class_name),'') is not null or p_subject_id is not null) then
    return jsonb_build_object('ok',false,'error','scope_input_invalid');
  end if;
  if v_contract.scope_type='class'
     and (nullif(trim(p_class_name),'') is null or p_subject_id is not null) then
    return jsonb_build_object('ok',false,'error','scope_input_invalid');
  end if;
  if v_contract.scope_type='class_subject'
     and (nullif(trim(p_class_name),'') is null or p_subject_id is null) then
    return jsonb_build_object('ok',false,'error','scope_input_invalid');
  end if;
  if v_contract.scope_type='subject' and p_subject_id is null then
    return jsonb_build_object('ok',false,'error','scope_input_invalid');
  end if;

  -- Permission must be checked before telling the caller that confirmation is needed.
  if not private.web_has_permission(
    p_session_token,v_contract.permission_key,
    nullif(trim(p_class_name),''),p_subject_id
  ) then
    return jsonb_build_object('ok',false,'error','permission_denied');
  end if;

  -- This signature is strictly the preflight phase. A boolean claim cannot resume execution.
  if p_confirmed is true then
    return jsonb_build_object('ok',false,'error','confirmation_proof_required');
  end if;

  return jsonb_build_object(
    'ok',true,'authorized',true,
    'action',v_contract.action,'rpc',v_contract.rpc,'risk',v_contract.risk,
    'permission_key',v_contract.permission_key,'scope_type',v_contract.scope_type,
    'classification',v_contract.classification,
    'confirmation_required',v_contract.confirmation_required,
    'execution_ready',not v_contract.confirmation_required,
    'session_id',v_session_id,'teacher_id',v_sess.teacher_id,'school_id',v_sess.school_id
  );
exception when others then
  return jsonb_build_object('ok',false,'error','execution_authorization_failed');
end;
$function$;


-- Execution phase: required proof fields deliberately have no DEFAULT values.
-- This overload only accepts a server-consumed confirmation bound to the current
-- session, teacher, school, action, RPC, risk policy, and exact stored execution scope.
create or replace function public.rpc_ai_execution_authorize(
  p_session_token text,
  p_action text,
  p_rpc text,
  p_permission_key text,
  p_class_name text,
  p_subject_id bigint,
  p_confirmed boolean,
  p_confirmation_id text,
  p_action_digest text,
  p_execution_idempotency_key text
) returns jsonb
language plpgsql
security definer
set search_path = public, private, extensions, pg_temp
as $function$
declare
  v_sess record;
  v_contract record;
  v_permission record;
  v_confirmation record;
  v_execution_scope jsonb;
  v_session_id text;
  v_stored_class_name text;
  v_stored_subject_id bigint;
  v_expected_execution_key text;
  v_authorization_replay boolean := false;
begin
  if nullif(trim(p_session_token),'') is null
     or nullif(trim(p_action),'') is null
     or nullif(trim(p_rpc),'') is null
     or nullif(trim(p_permission_key),'') is null
     or nullif(trim(p_confirmation_id),'') is null
     or nullif(trim(p_action_digest),'') is null
     or p_action_digest !~ '^[a-fA-F0-9]{64}$'
     or nullif(trim(p_execution_idempotency_key),'') is null
     or p_confirmed is not true then
    return jsonb_build_object('ok',false,'error','confirmation_execution_proof_missing');
  end if;


  select s.teacher_id,s.school_id,s.role
    into v_sess
    from public.app_web_sessions s
    join public.teachers t
      on t.teacher_id=s.teacher_id
     and t.school_id=s.school_id
     and t.role=s.role
   where s.session_token=p_session_token
     and s.expires_at>now()
     and t.status='active'
   limit 1;

  if not found then
    return jsonb_build_object('ok',false,'error','invalid_session');
  end if;

  v_session_id := encode(digest(p_session_token,'sha256'),'hex');

  v_expected_execution_key := 'ai_confirm_' || encode(
    digest(v_session_id || ':' || trim(p_confirmation_id) || ':' || lower(trim(p_action_digest)),'sha256'),
    'hex'
  );
  if trim(p_execution_idempotency_key) <> v_expected_execution_key then
    return jsonb_build_object('ok',false,'error','execution_idempotency_binding_mismatch');
  end if;


  if p_action !~ '^[a-z0-9_]+$'
     or p_rpc !~ '^rpc_[a-z0-9_]+$'
     or p_rpc in (
       'rpc_ai_confirmation_create','rpc_ai_confirmation_consume','rpc_ai_confirmation_cancel',
       'rpc_web_session_verify','rpc_teacher_login','rpc_teacher_web_login',
       'rpc_app_login_bind','rpc_app_session_poll','rpc_teacher_card_login_start','rpc_qr_resolve'
     ) then
    return jsonb_build_object('ok',false,'error','internal_or_invalid_rpc');
  end if;

  select action,rpc,risk,confirmation_required,permission_key,scope_type,classification
    into v_contract
    from private.ai_action_execution_registry
   where action=p_action
     and rpc=p_rpc
     and active=true
   limit 1;

  if not found then
    return jsonb_build_object('ok',false,'error','action_not_allowed');
  end if;

  if v_contract.classification = 'multi_action_denied' then
    return jsonb_build_object('ok',false,'error','multi_action_denied');
  end if;

  if v_contract.permission_key is null or v_contract.scope_type is null then
    return jsonb_build_object('ok',false,'error','action_permission_unmapped');
  end if;

  if p_permission_key <> v_contract.permission_key then
    return jsonb_build_object('ok',false,'error','permission_binding_mismatch');
  end if;

  select permission_key,scope_type,is_active
    into v_permission
    from public.permission_definitions
   where permission_key=v_contract.permission_key
     and is_active=true
   limit 1;

  if not found or v_permission.scope_type <> v_contract.scope_type then
    return jsonb_build_object('ok',false,'error','permission_contract_invalid');
  end if;

  if v_contract.confirmation_required is not true then
    return jsonb_build_object('ok',false,'error','confirmation_not_required');
  end if;

  if v_contract.scope_type='global'
     and (nullif(trim(p_class_name),'') is not null or p_subject_id is not null) then
    return jsonb_build_object('ok',false,'error','scope_input_invalid');
  end if;
  if v_contract.scope_type='class'
     and (nullif(trim(p_class_name),'') is null or p_subject_id is not null) then
    return jsonb_build_object('ok',false,'error','scope_input_invalid');
  end if;
  if v_contract.scope_type='class_subject'
     and (nullif(trim(p_class_name),'') is null or p_subject_id is null) then
    return jsonb_build_object('ok',false,'error','scope_input_invalid');
  end if;
  if v_contract.scope_type='subject' and p_subject_id is null then
    return jsonb_build_object('ok',false,'error','scope_input_invalid');
  end if;

  -- Lock the consumed record so its state and authority cannot change during this check.
  select *
    into v_confirmation
    from public.ai_confirmation_pending
   where confirmation_id=trim(p_confirmation_id)
   for update;

  if not found then
    return jsonb_build_object('ok',false,'error','confirmation_not_found');
  end if;

  if v_confirmation.session_id <> v_session_id
     or v_confirmation.teacher_id <> v_sess.teacher_id
     or v_confirmation.school_id <> v_sess.school_id then
    return jsonb_build_object('ok',false,'error','confirmation_scope_mismatch');
  end if;

  if v_confirmation.cancelled_at is not null then
    return jsonb_build_object('ok',false,'error','confirmation_cancelled');
  end if;
  if v_confirmation.consumed_at is null then
    return jsonb_build_object('ok',false,'error','confirmation_not_consumed');
  end if;
  if v_confirmation.execution_authorized_at is not null then
    if v_confirmation.execution_idempotency_key is distinct from trim(p_execution_idempotency_key) then
      return jsonb_build_object('ok',false,'error','confirmation_already_authorized');
    end if;
    -- Once authorization was claimed before expiry, the same key may safely replay
    -- even if the original confirmation expires while the caller retries transport.
    v_authorization_replay := true;
  elsif v_confirmation.expires_at <= now() then
    -- Expiry blocks only the first authorization claim.
    return jsonb_build_object('ok',false,'error','confirmation_expired');
  end if;
  if v_confirmation.action_digest <> trim(p_action_digest) then
    return jsonb_build_object('ok',false,'error','confirmation_digest_mismatch');
  end if;
  if v_confirmation.action <> p_action
     or v_confirmation.resolved_rpc <> p_rpc then
    return jsonb_build_object('ok',false,'error','confirmation_action_mismatch');
  end if;
  if v_confirmation.risk_class <> v_contract.risk then
    return jsonb_build_object('ok',false,'error','confirmation_risk_changed');
  end if;

  v_execution_scope := v_confirmation.resolved_args -> '__scms_execution_scope';
  if jsonb_typeof(v_execution_scope) is distinct from 'object'
     or not (v_execution_scope ? 'class_name')
     or not (v_execution_scope ? 'subject_id') then
    return jsonb_build_object('ok',false,'error','confirmation_scope_missing');
  end if;

  if jsonb_typeof(v_execution_scope -> 'class_name') not in ('string','null')
     or jsonb_typeof(v_execution_scope -> 'subject_id') not in ('number','string','null')
     or (
       v_execution_scope ->> 'subject_id' is not null
       and v_execution_scope ->> 'subject_id' !~ '^-?[0-9]+$'
     ) then
    return jsonb_build_object('ok',false,'error','confirmation_scope_invalid');
  end if;

  v_stored_class_name := nullif(trim(v_execution_scope ->> 'class_name'),'');
  v_stored_subject_id := case
    when v_execution_scope -> 'subject_id' is null
      or v_execution_scope -> 'subject_id' = 'null'::jsonb then null
    else (v_execution_scope ->> 'subject_id')::bigint
  end;

  if v_stored_class_name is distinct from nullif(trim(p_class_name),'')
     or v_stored_subject_id is distinct from p_subject_id then
    return jsonb_build_object('ok',false,'error','confirmation_scope_mismatch');
  end if;

  -- Re-check current permission at execution time; a revoked role/assignment blocks resume.
  if not private.web_has_permission(
    p_session_token,v_contract.permission_key,
    nullif(trim(p_class_name),''),p_subject_id
  ) then
    return jsonb_build_object('ok',false,'error','permission_denied');
  end if;

  -- Atomically claim once; the deterministic key makes transport retries safe
  -- while preventing the same confirmation from authorizing a different attempt.
  if not v_authorization_replay then
    update public.ai_confirmation_pending
       set execution_authorized_at=now(),
           execution_idempotency_key=trim(p_execution_idempotency_key)
     where confirmation_id=v_confirmation.confirmation_id
       and consumed_at is not null
       and cancelled_at is null
       and execution_authorized_at is null
       and expires_at>now()
     returning * into v_confirmation;

    if not found then
      return jsonb_build_object('ok',false,'error','confirmation_authorization_conflict');
    end if;
  end if;

  return jsonb_build_object(
    'ok',true,'authorized',true,
    'action',v_contract.action,'rpc',v_contract.rpc,'risk',v_contract.risk,
    'permission_key',v_contract.permission_key,'scope_type',v_contract.scope_type,
    'classification',v_contract.classification,
    'confirmation_required',v_contract.confirmation_required,
    'execution_ready',true,
    'confirmation_consumed',true,
    'confirmation_id',v_confirmation.confirmation_id,
    'action_digest',v_confirmation.action_digest,
    'execution_idempotency_key',v_confirmation.execution_idempotency_key,
    'execution_authorization_replayed',v_authorization_replay,
    'execution_authorized_at',v_confirmation.execution_authorized_at,
    'session_id',v_session_id,'teacher_id',v_sess.teacher_id,'school_id',v_sess.school_id
  );
exception when others then
  return jsonb_build_object('ok',false,'error','execution_authorization_failed');
end;
$function$;

revoke all on function public.rpc_ai_execution_authorize(text,text,text,text,text,bigint,boolean) from public,anon,authenticated;
grant execute on function public.rpc_ai_execution_authorize(text,text,text,text,text,bigint,boolean) to anon,authenticated;

revoke all on function public.rpc_ai_execution_authorize(text,text,text,text,text,bigint,boolean,text,text,text) from public,anon,authenticated;
grant execute on function public.rpc_ai_execution_authorize(text,text,text,text,text,bigint,boolean,text,text,text) to anon,authenticated;

notify pgrst, 'reload schema';

     ) then
    return jsonb_build_object('ok',false,'error','confirmation_scope_invalid');
  end if;

  v_stored_class_name := nullif(trim(v_execution_scope ->> 'class_name'),'');
  v_stored_subject_id := case
    when v_execution_scope -> 'subject_id' is null
      or v_execution_scope -> 'subject_id' = 'null'::jsonb then null
    else (v_execution_scope ->> 'subject_id')::bigint
  end;

  if v_stored_class_name is distinct from nullif(trim(p_class_name),'')
     or v_stored_subject_id is distinct from p_subject_id then
    return jsonb_build_object('ok',false,'error','confirmation_scope_mismatch');
  end if;

  -- Re-check current permission at execution time; a revoked role/assignment blocks resume.
  if not private.web_has_permission(
    p_session_token,v_contract.permission_key,
    nullif(trim(p_class_name),''),p_subject_id
  ) then
    return jsonb_build_object('ok',false,'error','permission_denied');
  end if;

  -- Atomically claim once; the deterministic key makes transport retries safe
  -- while preventing the same confirmation from authorizing a different attempt.
  if not v_authorization_replay then
    update public.ai_confirmation_pending
       set execution_authorized_at=now(),
           execution_idempotency_key=trim(p_execution_idempotency_key)
     where confirmation_id=v_confirmation.confirmation_id
       and consumed_at is not null
       and cancelled_at is null
       and execution_authorized_at is null
       and expires_at>now()
     returning * into v_confirmation;

    if not found then
      return jsonb_build_object('ok',false,'error','confirmation_authorization_conflict');
    end if;
  end if;

  return jsonb_build_object(
    'ok',true,'authorized',true,
    'action',v_contract.action,'rpc',v_contract.rpc,'risk',v_contract.risk,
    'permission_key',v_contract.permission_key,'scope_type',v_contract.scope_type,
    'classification',v_contract.classification,
    'confirmation_required',v_contract.confirmation_required,
    'execution_ready',true,
    'confirmation_consumed',true,
    'confirmation_id',v_confirmation.confirmation_id,
    'action_digest',v_confirmation.action_digest,
    'execution_idempotency_key',v_confirmation.execution_idempotency_key,
    'execution_authorization_replayed',v_authorization_replay,
    'execution_authorized_at',v_confirmation.execution_authorized_at,
    'session_id',v_session_id,'teacher_id',v_sess.teacher_id,'school_id',v_sess.school_id
  );
exception when others then
  return jsonb_build_object('ok',false,'error','execution_authorization_failed');
end;
$function$;

revoke all on function public.rpc_ai_execution_authorize(text,text,text,text,text,bigint,boolean) from public,anon,authenticated;
grant execute on function public.rpc_ai_execution_authorize(text,text,text,text,text,bigint,boolean) to anon,authenticated;

revoke all on function public.rpc_ai_execution_authorize(text,text,text,text,text,bigint,boolean,text,text,text) from public,anon,authenticated;
grant execute on function public.rpc_ai_execution_authorize(text,text,text,text,text,bigint,boolean,text,text,text) to anon,authenticated;

notify pgrst, 'reload schema';

     or nullif(trim(p_execution_idempotency_key),'') is null
     or p_confirmed is not true then
    return jsonb_build_object('ok',false,'error','confirmation_execution_proof_missing');
  end if;

  select s.teacher_id,s.school_id,s.role
    into v_sess
    from public.app_web_sessions s
    join public.teachers t
      on t.teacher_id=s.teacher_id
     and t.school_id=s.school_id
     and t.role=s.role
   where s.session_token=p_session_token
     and s.expires_at>now()
     and t.status='active'
   limit 1;

  if not found then
    return jsonb_build_object('ok',false,'error','invalid_session');
  end if;

  v_session_id := encode(digest(p_session_token,'sha256'),'hex');

  v_expected_execution_key := 'ai_confirm_' || encode(
    digest(v_session_id || ':' || trim(p_confirmation_id) || ':' || lower(trim(p_action_digest)),'sha256'),
    'hex'
  );
  if trim(p_execution_idempotency_key) <> v_expected_execution_key then
    return jsonb_build_object('ok',false,'error','execution_idempotency_binding_mismatch');
  end if;


  if p_action !~ '^[a-z0-9_]+$'
     or p_rpc !~ '^rpc_[a-z0-9_]+$'
     or p_rpc in (
       'rpc_ai_confirmation_create','rpc_ai_confirmation_consume','rpc_ai_confirmation_cancel',
       'rpc_web_session_verify','rpc_teacher_login','rpc_teacher_web_login',
       'rpc_app_login_bind','rpc_app_session_poll','rpc_teacher_card_login_start','rpc_qr_resolve'
     ) then
    return jsonb_build_object('ok',false,'error','internal_or_invalid_rpc');
  end if;

  select action,rpc,risk,confirmation_required,permission_key,scope_type,classification
    into v_contract
    from private.ai_action_execution_registry
   where action=p_action
     and rpc=p_rpc
     and active=true
   limit 1;

  if not found then
    return jsonb_build_object('ok',false,'error','action_not_allowed');
  end if;

  if v_contract.classification = 'multi_action_denied' then
    return jsonb_build_object('ok',false,'error','multi_action_denied');
  end if;

  if v_contract.permission_key is null or v_contract.scope_type is null then
    return jsonb_build_object('ok',false,'error','action_permission_unmapped');
  end if;

  if p_permission_key <> v_contract.permission_key then
    return jsonb_build_object('ok',false,'error','permission_binding_mismatch');
  end if;

  select permission_key,scope_type,is_active
    into v_permission
    from public.permission_definitions
   where permission_key=v_contract.permission_key
     and is_active=true
   limit 1;

  if not found or v_permission.scope_type <> v_contract.scope_type then
    return jsonb_build_object('ok',false,'error','permission_contract_invalid');
  end if;

  if v_contract.confirmation_required is not true then
    return jsonb_build_object('ok',false,'error','confirmation_not_required');
  end if;

  if v_contract.scope_type='global'
     and (nullif(trim(p_class_name),'') is not null or p_subject_id is not null) then
    return jsonb_build_object('ok',false,'error','scope_input_invalid');
  end if;
  if v_contract.scope_type='class'
     and (nullif(trim(p_class_name),'') is null or p_subject_id is not null) then
    return jsonb_build_object('ok',false,'error','scope_input_invalid');
  end if;
  if v_contract.scope_type='class_subject'
     and (nullif(trim(p_class_name),'') is null or p_subject_id is null) then
    return jsonb_build_object('ok',false,'error','scope_input_invalid');
  end if;
  if v_contract.scope_type='subject' and p_subject_id is null then
    return jsonb_build_object('ok',false,'error','scope_input_invalid');
  end if;

  -- Lock the consumed record so its state and authority cannot change during this check.
  select *
    into v_confirmation
    from public.ai_confirmation_pending
   where confirmation_id=trim(p_confirmation_id)
   for update;

  if not found then
    return jsonb_build_object('ok',false,'error','confirmation_not_found');
  end if;

  if v_confirmation.session_id <> v_session_id
     or v_confirmation.teacher_id <> v_sess.teacher_id
     or v_confirmation.school_id <> v_sess.school_id then
    return jsonb_build_object('ok',false,'error','confirmation_scope_mismatch');
  end if;

  if v_confirmation.cancelled_at is not null then
    return jsonb_build_object('ok',false,'error','confirmation_cancelled');
  end if;
  if v_confirmation.consumed_at is null then
    return jsonb_build_object('ok',false,'error','confirmation_not_consumed');
  end if;
  if v_confirmation.execution_authorized_at is not null then
    if v_confirmation.execution_idempotency_key is distinct from trim(p_execution_idempotency_key) then
      return jsonb_build_object('ok',false,'error','confirmation_already_authorized');
    end if;
    v_authorization_replay := true;
  end if;
  if v_confirmation.expires_at <= now() then
    return jsonb_build_object('ok',false,'error','confirmation_expired');
  end if;
  if v_confirmation.action_digest <> trim(p_action_digest) then
    return jsonb_build_object('ok',false,'error','confirmation_digest_mismatch');
  end if;
  if v_confirmation.action <> p_action
     or v_confirmation.resolved_rpc <> p_rpc then
    return jsonb_build_object('ok',false,'error','confirmation_action_mismatch');
  end if;
  if v_confirmation.risk_class <> v_contract.risk then
    return jsonb_build_object('ok',false,'error','confirmation_risk_changed');
  end if;

  v_execution_scope := v_confirmation.resolved_args -> '__scms_execution_scope';
  if jsonb_typeof(v_execution_scope) is distinct from 'object'
     or not (v_execution_scope ? 'class_name')
     or not (v_execution_scope ? 'subject_id') then
    return jsonb_build_object('ok',false,'error','confirmation_scope_missing');
  end if;

  if jsonb_typeof(v_execution_scope -> 'class_name') not in ('string','null')
     or jsonb_typeof(v_execution_scope -> 'subject_id') not in ('number','string','null')
     or (
       v_execution_scope ->> 'subject_id' is not null
       and v_execution_scope ->> 'subject_id' !~ '^-?[0-9]+
    when v_execution_scope -> 'subject_id' is null
      or v_execution_scope -> 'subject_id' = 'null'::jsonb then null
    else (v_execution_scope ->> 'subject_id')::bigint
  end;

  if v_stored_class_name is distinct from nullif(trim(p_class_name),'')
     or v_stored_subject_id is distinct from p_subject_id then
    return jsonb_build_object('ok',false,'error','confirmation_scope_mismatch');
  end if;

  -- Re-check current permission at execution time; a revoked role/assignment blocks resume.
  if not private.web_has_permission(
    p_session_token,v_contract.permission_key,
    nullif(trim(p_class_name),''),p_subject_id
  ) then
    return jsonb_build_object('ok',false,'error','permission_denied');
  end if;

  -- Atomically claim once; the deterministic key makes transport retries safe
  -- while preventing the same confirmation from authorizing a different attempt.
  if not v_authorization_replay then
    update public.ai_confirmation_pending
       set execution_authorized_at=now(),
           execution_idempotency_key=trim(p_execution_idempotency_key)
     where confirmation_id=v_confirmation.confirmation_id
       and consumed_at is not null
       and cancelled_at is null
       and execution_authorized_at is null
       and expires_at>now()
     returning * into v_confirmation;

    if not found then
      return jsonb_build_object('ok',false,'error','confirmation_authorization_conflict');
    end if;
  end if;

  return jsonb_build_object(
    'ok',true,'authorized',true,
    'action',v_contract.action,'rpc',v_contract.rpc,'risk',v_contract.risk,
    'permission_key',v_contract.permission_key,'scope_type',v_contract.scope_type,
    'classification',v_contract.classification,
    'confirmation_required',v_contract.confirmation_required,
    'execution_ready',true,
    'confirmation_consumed',true,
    'confirmation_id',v_confirmation.confirmation_id,
    'action_digest',v_confirmation.action_digest,
    'execution_idempotency_key',v_confirmation.execution_idempotency_key,
    'execution_authorization_replayed',v_authorization_replay,
    'execution_authorized_at',v_confirmation.execution_authorized_at,
    'session_id',v_session_id,'teacher_id',v_sess.teacher_id,'school_id',v_sess.school_id
  );
exception when others then
  return jsonb_build_object('ok',false,'error','execution_authorization_failed');
end;
$function$;

revoke all on function public.rpc_ai_execution_authorize(text,text,text,text,text,bigint,boolean) from public,anon,authenticated;
grant execute on function public.rpc_ai_execution_authorize(text,text,text,text,text,bigint,boolean) to anon,authenticated;

revoke all on function public.rpc_ai_execution_authorize(text,text,text,text,text,bigint,boolean,text,text,text) from public,anon,authenticated;
grant execute on function public.rpc_ai_execution_authorize(text,text,text,text,text,bigint,boolean,text,text,text) to anon,authenticated;

notify pgrst, 'reload schema';

     ) then
    return jsonb_build_object('ok',false,'error','confirmation_scope_invalid');
  end if;

  v_stored_class_name := nullif(trim(v_execution_scope ->> 'class_name'),'');
  v_stored_subject_id := case
    when v_execution_scope -> 'subject_id' is null
      or v_execution_scope -> 'subject_id' = 'null'::jsonb then null
    else (v_execution_scope ->> 'subject_id')::bigint
  end;

  if v_stored_class_name is distinct from nullif(trim(p_class_name),'')
     or v_stored_subject_id is distinct from p_subject_id then
    return jsonb_build_object('ok',false,'error','confirmation_scope_mismatch');
  end if;

  -- Re-check current permission at execution time; a revoked role/assignment blocks resume.
  if not private.web_has_permission(
    p_session_token,v_contract.permission_key,
    nullif(trim(p_class_name),''),p_subject_id
  ) then
    return jsonb_build_object('ok',false,'error','permission_denied');
  end if;

  -- Atomically claim once; the deterministic key makes transport retries safe
  -- while preventing the same confirmation from authorizing a different attempt.
  if not v_authorization_replay then
    update public.ai_confirmation_pending
       set execution_authorized_at=now(),
           execution_idempotency_key=trim(p_execution_idempotency_key)
     where confirmation_id=v_confirmation.confirmation_id
       and consumed_at is not null
       and cancelled_at is null
       and execution_authorized_at is null
       and expires_at>now()
     returning * into v_confirmation;

    if not found then
      return jsonb_build_object('ok',false,'error','confirmation_authorization_conflict');
    end if;
  end if;

  return jsonb_build_object(
    'ok',true,'authorized',true,
    'action',v_contract.action,'rpc',v_contract.rpc,'risk',v_contract.risk,
    'permission_key',v_contract.permission_key,'scope_type',v_contract.scope_type,
    'classification',v_contract.classification,
    'confirmation_required',v_contract.confirmation_required,
    'execution_ready',true,
    'confirmation_consumed',true,
    'confirmation_id',v_confirmation.confirmation_id,
    'action_digest',v_confirmation.action_digest,
    'execution_idempotency_key',v_confirmation.execution_idempotency_key,
    'execution_authorization_replayed',v_authorization_replay,
    'execution_authorized_at',v_confirmation.execution_authorized_at,
    'session_id',v_session_id,'teacher_id',v_sess.teacher_id,'school_id',v_sess.school_id
  );
exception when others then
  return jsonb_build_object('ok',false,'error','execution_authorization_failed');
end;
$function$;

revoke all on function public.rpc_ai_execution_authorize(text,text,text,text,text,bigint,boolean) from public,anon,authenticated;
grant execute on function public.rpc_ai_execution_authorize(text,text,text,text,text,bigint,boolean) to anon,authenticated;

revoke all on function public.rpc_ai_execution_authorize(text,text,text,text,text,bigint,boolean,text,text,text) from public,anon,authenticated;
grant execute on function public.rpc_ai_execution_authorize(text,text,text,text,text,bigint,boolean,text,text,text) to anon,authenticated;

notify pgrst, 'reload schema';

     ) then
    return jsonb_build_object('ok',false,'error','confirmation_scope_invalid');
  end if;

  v_stored_class_name := nullif(trim(v_execution_scope ->> 'class_name'),'');
  v_stored_subject_id := case
    when v_execution_scope -> 'subject_id' is null
      or v_execution_scope -> 'subject_id' = 'null'::jsonb then null
    else (v_execution_scope ->> 'subject_id')::bigint
  end;

  if v_stored_class_name is distinct from nullif(trim(p_class_name),'')
     or v_stored_subject_id is distinct from p_subject_id then
    return jsonb_build_object('ok',false,'error','confirmation_scope_mismatch');
  end if;

  -- Re-check current permission at execution time; a revoked role/assignment blocks resume.
  if not private.web_has_permission(
    p_session_token,v_contract.permission_key,
    nullif(trim(p_class_name),''),p_subject_id
  ) then
    return jsonb_build_object('ok',false,'error','permission_denied');
  end if;

  -- Atomically claim once; the deterministic key makes transport retries safe
  -- while preventing the same confirmation from authorizing a different attempt.
  if not v_authorization_replay then
    update public.ai_confirmation_pending
       set execution_authorized_at=now(),
           execution_idempotency_key=trim(p_execution_idempotency_key)
     where confirmation_id=v_confirmation.confirmation_id
       and consumed_at is not null
       and cancelled_at is null
       and execution_authorized_at is null
       and expires_at>now()
     returning * into v_confirmation;

    if not found then
      return jsonb_build_object('ok',false,'error','confirmation_authorization_conflict');
    end if;
  end if;

  return jsonb_build_object(
    'ok',true,'authorized',true,
    'action',v_contract.action,'rpc',v_contract.rpc,'risk',v_contract.risk,
    'permission_key',v_contract.permission_key,'scope_type',v_contract.scope_type,
    'classification',v_contract.classification,
    'confirmation_required',v_contract.confirmation_required,
    'execution_ready',true,
    'confirmation_consumed',true,
    'confirmation_id',v_confirmation.confirmation_id,
    'action_digest',v_confirmation.action_digest,
    'execution_idempotency_key',v_confirmation.execution_idempotency_key,
    'execution_authorization_replayed',v_authorization_replay,
    'execution_authorized_at',v_confirmation.execution_authorized_at,
    'session_id',v_session_id,'teacher_id',v_sess.teacher_id,'school_id',v_sess.school_id
  );
exception when others then
  return jsonb_build_object('ok',false,'error','execution_authorization_failed');
end;
$function$;

revoke all on function public.rpc_ai_execution_authorize(text,text,text,text,text,bigint,boolean) from public,anon,authenticated;
grant execute on function public.rpc_ai_execution_authorize(text,text,text,text,text,bigint,boolean) to anon,authenticated;

revoke all on function public.rpc_ai_execution_authorize(text,text,text,text,text,bigint,boolean,text,text,text) from public,anon,authenticated;
grant execute on function public.rpc_ai_execution_authorize(text,text,text,text,text,bigint,boolean,text,text,text) to anon,authenticated;

notify pgrst, 'reload schema';

     ) then
    return jsonb_build_object('ok',false,'error','confirmation_scope_invalid');
  end if;

  v_stored_class_name := nullif(trim(v_execution_scope ->> 'class_name'),'');
  v_stored_subject_id := case
    when v_execution_scope -> 'subject_id' is null
      or v_execution_scope -> 'subject_id' = 'null'::jsonb then null
    else (v_execution_scope ->> 'subject_id')::bigint
  end;

  if v_stored_class_name is distinct from nullif(trim(p_class_name),'')
     or v_stored_subject_id is distinct from p_subject_id then
    return jsonb_build_object('ok',false,'error','confirmation_scope_mismatch');
  end if;

  -- Re-check current permission at execution time; a revoked role/assignment blocks resume.
  if not private.web_has_permission(
    p_session_token,v_contract.permission_key,
    nullif(trim(p_class_name),''),p_subject_id
  ) then
    return jsonb_build_object('ok',false,'error','permission_denied');
  end if;

  -- Atomically claim once; the deterministic key makes transport retries safe
  -- while preventing the same confirmation from authorizing a different attempt.
  if not v_authorization_replay then
    update public.ai_confirmation_pending
       set execution_authorized_at=now(),
           execution_idempotency_key=trim(p_execution_idempotency_key)
     where confirmation_id=v_confirmation.confirmation_id
       and consumed_at is not null
       and cancelled_at is null
       and execution_authorized_at is null
       and expires_at>now()
     returning * into v_confirmation;

    if not found then
      return jsonb_build_object('ok',false,'error','confirmation_authorization_conflict');
    end if;
  end if;

  return jsonb_build_object(
    'ok',true,'authorized',true,
    'action',v_contract.action,'rpc',v_contract.rpc,'risk',v_contract.risk,
    'permission_key',v_contract.permission_key,'scope_type',v_contract.scope_type,
    'classification',v_contract.classification,
    'confirmation_required',v_contract.confirmation_required,
    'execution_ready',true,
    'confirmation_consumed',true,
    'confirmation_id',v_confirmation.confirmation_id,
    'action_digest',v_confirmation.action_digest,
    'execution_idempotency_key',v_confirmation.execution_idempotency_key,
    'execution_authorization_replayed',v_authorization_replay,
    'execution_authorized_at',v_confirmation.execution_authorized_at,
    'session_id',v_session_id,'teacher_id',v_sess.teacher_id,'school_id',v_sess.school_id
  );
exception when others then
  return jsonb_build_object('ok',false,'error','execution_authorization_failed');
end;
$function$;

revoke all on function public.rpc_ai_execution_authorize(text,text,text,text,text,bigint,boolean) from public,anon,authenticated;
grant execute on function public.rpc_ai_execution_authorize(text,text,text,text,text,bigint,boolean) to anon,authenticated;

revoke all on function public.rpc_ai_execution_authorize(text,text,text,text,text,bigint,boolean,text,text,text) from public,anon,authenticated;
grant execute on function public.rpc_ai_execution_authorize(text,text,text,text,text,bigint,boolean,text,text,text) to anon,authenticated;

notify pgrst, 'reload schema';

     or nullif(trim(p_execution_idempotency_key),'') is null
     or p_confirmed is not true then
    return jsonb_build_object('ok',false,'error','confirmation_execution_proof_missing');
  end if;

  select s.teacher_id,s.school_id,s.role
    into v_sess
    from public.app_web_sessions s
    join public.teachers t
      on t.teacher_id=s.teacher_id
     and t.school_id=s.school_id
     and t.role=s.role
   where s.session_token=p_session_token
     and s.expires_at>now()
     and t.status='active'
   limit 1;

  if not found then
    return jsonb_build_object('ok',false,'error','invalid_session');
  end if;

  v_session_id := encode(digest(p_session_token,'sha256'),'hex');

  v_expected_execution_key := 'ai_confirm_' || encode(
    digest(v_session_id || ':' || trim(p_confirmation_id) || ':' || lower(trim(p_action_digest)),'sha256'),
    'hex'
  );
  if trim(p_execution_idempotency_key) <> v_expected_execution_key then
    return jsonb_build_object('ok',false,'error','execution_idempotency_binding_mismatch');
  end if;


  if p_action !~ '^[a-z0-9_]+$'
     or p_rpc !~ '^rpc_[a-z0-9_]+$'
     or p_rpc in (
       'rpc_ai_confirmation_create','rpc_ai_confirmation_consume','rpc_ai_confirmation_cancel',
       'rpc_web_session_verify','rpc_teacher_login','rpc_teacher_web_login',
       'rpc_app_login_bind','rpc_app_session_poll','rpc_teacher_card_login_start','rpc_qr_resolve'
     ) then
    return jsonb_build_object('ok',false,'error','internal_or_invalid_rpc');
  end if;

  select action,rpc,risk,confirmation_required,permission_key,scope_type,classification
    into v_contract
    from private.ai_action_execution_registry
   where action=p_action
     and rpc=p_rpc
     and active=true
   limit 1;

  if not found then
    return jsonb_build_object('ok',false,'error','action_not_allowed');
  end if;

  if v_contract.classification = 'multi_action_denied' then
    return jsonb_build_object('ok',false,'error','multi_action_denied');
  end if;

  if v_contract.permission_key is null or v_contract.scope_type is null then
    return jsonb_build_object('ok',false,'error','action_permission_unmapped');
  end if;

  if p_permission_key <> v_contract.permission_key then
    return jsonb_build_object('ok',false,'error','permission_binding_mismatch');
  end if;

  select permission_key,scope_type,is_active
    into v_permission
    from public.permission_definitions
   where permission_key=v_contract.permission_key
     and is_active=true
   limit 1;

  if not found or v_permission.scope_type <> v_contract.scope_type then
    return jsonb_build_object('ok',false,'error','permission_contract_invalid');
  end if;

  if v_contract.confirmation_required is not true then
    return jsonb_build_object('ok',false,'error','confirmation_not_required');
  end if;

  if v_contract.scope_type='global'
     and (nullif(trim(p_class_name),'') is not null or p_subject_id is not null) then
    return jsonb_build_object('ok',false,'error','scope_input_invalid');
  end if;
  if v_contract.scope_type='class'
     and (nullif(trim(p_class_name),'') is null or p_subject_id is not null) then
    return jsonb_build_object('ok',false,'error','scope_input_invalid');
  end if;
  if v_contract.scope_type='class_subject'
     and (nullif(trim(p_class_name),'') is null or p_subject_id is null) then
    return jsonb_build_object('ok',false,'error','scope_input_invalid');
  end if;
  if v_contract.scope_type='subject' and p_subject_id is null then
    return jsonb_build_object('ok',false,'error','scope_input_invalid');
  end if;

  -- Lock the consumed record so its state and authority cannot change during this check.
  select *
    into v_confirmation
    from public.ai_confirmation_pending
   where confirmation_id=trim(p_confirmation_id)
   for update;

  if not found then
    return jsonb_build_object('ok',false,'error','confirmation_not_found');
  end if;

  if v_confirmation.session_id <> v_session_id
     or v_confirmation.teacher_id <> v_sess.teacher_id
     or v_confirmation.school_id <> v_sess.school_id then
    return jsonb_build_object('ok',false,'error','confirmation_scope_mismatch');
  end if;

  if v_confirmation.cancelled_at is not null then
    return jsonb_build_object('ok',false,'error','confirmation_cancelled');
  end if;
  if v_confirmation.consumed_at is null then
    return jsonb_build_object('ok',false,'error','confirmation_not_consumed');
  end if;
  if v_confirmation.execution_authorized_at is not null then
    if v_confirmation.execution_idempotency_key is distinct from trim(p_execution_idempotency_key) then
      return jsonb_build_object('ok',false,'error','confirmation_already_authorized');
    end if;
    v_authorization_replay := true;
  end if;
  if v_confirmation.expires_at <= now() then
    return jsonb_build_object('ok',false,'error','confirmation_expired');
  end if;
  if v_confirmation.action_digest <> trim(p_action_digest) then
    return jsonb_build_object('ok',false,'error','confirmation_digest_mismatch');
  end if;
  if v_confirmation.action <> p_action
     or v_confirmation.resolved_rpc <> p_rpc then
    return jsonb_build_object('ok',false,'error','confirmation_action_mismatch');
  end if;
  if v_confirmation.risk_class <> v_contract.risk then
    return jsonb_build_object('ok',false,'error','confirmation_risk_changed');
  end if;

  v_execution_scope := v_confirmation.resolved_args -> '__scms_execution_scope';
  if jsonb_typeof(v_execution_scope) is distinct from 'object'
     or not (v_execution_scope ? 'class_name')
     or not (v_execution_scope ? 'subject_id') then
    return jsonb_build_object('ok',false,'error','confirmation_scope_missing');
  end if;

  if jsonb_typeof(v_execution_scope -> 'class_name') not in ('string','null')
     or jsonb_typeof(v_execution_scope -> 'subject_id') not in ('number','string','null')
     or (
       v_execution_scope ->> 'subject_id' is not null
       and v_execution_scope ->> 'subject_id' !~ '^-?[0-9]+
    when v_execution_scope -> 'subject_id' is null
      or v_execution_scope -> 'subject_id' = 'null'::jsonb then null
    else (v_execution_scope ->> 'subject_id')::bigint
  end;

  if v_stored_class_name is distinct from nullif(trim(p_class_name),'')
     or v_stored_subject_id is distinct from p_subject_id then
    return jsonb_build_object('ok',false,'error','confirmation_scope_mismatch');
  end if;

  -- Re-check current permission at execution time; a revoked role/assignment blocks resume.
  if not private.web_has_permission(
    p_session_token,v_contract.permission_key,
    nullif(trim(p_class_name),''),p_subject_id
  ) then
    return jsonb_build_object('ok',false,'error','permission_denied');
  end if;

  -- Atomically claim once; the deterministic key makes transport retries safe
  -- while preventing the same confirmation from authorizing a different attempt.
  if not v_authorization_replay then
    update public.ai_confirmation_pending
       set execution_authorized_at=now(),
           execution_idempotency_key=trim(p_execution_idempotency_key)
     where confirmation_id=v_confirmation.confirmation_id
       and consumed_at is not null
       and cancelled_at is null
       and execution_authorized_at is null
       and expires_at>now()
     returning * into v_confirmation;

    if not found then
      return jsonb_build_object('ok',false,'error','confirmation_authorization_conflict');
    end if;
  end if;

  return jsonb_build_object(
    'ok',true,'authorized',true,
    'action',v_contract.action,'rpc',v_contract.rpc,'risk',v_contract.risk,
    'permission_key',v_contract.permission_key,'scope_type',v_contract.scope_type,
    'classification',v_contract.classification,
    'confirmation_required',v_contract.confirmation_required,
    'execution_ready',true,
    'confirmation_consumed',true,
    'confirmation_id',v_confirmation.confirmation_id,
    'action_digest',v_confirmation.action_digest,
    'execution_idempotency_key',v_confirmation.execution_idempotency_key,
    'execution_authorization_replayed',v_authorization_replay,
    'execution_authorized_at',v_confirmation.execution_authorized_at,
    'session_id',v_session_id,'teacher_id',v_sess.teacher_id,'school_id',v_sess.school_id
  );
exception when others then
  return jsonb_build_object('ok',false,'error','execution_authorization_failed');
end;
$function$;

revoke all on function public.rpc_ai_execution_authorize(text,text,text,text,text,bigint,boolean) from public,anon,authenticated;
grant execute on function public.rpc_ai_execution_authorize(text,text,text,text,text,bigint,boolean) to anon,authenticated;

revoke all on function public.rpc_ai_execution_authorize(text,text,text,text,text,bigint,boolean,text,text,text) from public,anon,authenticated;
grant execute on function public.rpc_ai_execution_authorize(text,text,text,text,text,bigint,boolean,text,text,text) to anon,authenticated;

notify pgrst, 'reload schema';

     ) then
    return jsonb_build_object('ok',false,'error','confirmation_scope_invalid');
  end if;

  v_stored_class_name := nullif(trim(v_execution_scope ->> 'class_name'),'');
  v_stored_subject_id := case
    when v_execution_scope -> 'subject_id' is null
      or v_execution_scope -> 'subject_id' = 'null'::jsonb then null
    else (v_execution_scope ->> 'subject_id')::bigint
  end;

  if v_stored_class_name is distinct from nullif(trim(p_class_name),'')
     or v_stored_subject_id is distinct from p_subject_id then
    return jsonb_build_object('ok',false,'error','confirmation_scope_mismatch');
  end if;

  -- Re-check current permission at execution time; a revoked role/assignment blocks resume.
  if not private.web_has_permission(
    p_session_token,v_contract.permission_key,
    nullif(trim(p_class_name),''),p_subject_id
  ) then
    return jsonb_build_object('ok',false,'error','permission_denied');
  end if;

  -- Atomically claim once; the deterministic key makes transport retries safe
  -- while preventing the same confirmation from authorizing a different attempt.
  if not v_authorization_replay then
    update public.ai_confirmation_pending
       set execution_authorized_at=now(),
           execution_idempotency_key=trim(p_execution_idempotency_key)
     where confirmation_id=v_confirmation.confirmation_id
       and consumed_at is not null
       and cancelled_at is null
       and execution_authorized_at is null
       and expires_at>now()
     returning * into v_confirmation;

    if not found then
      return jsonb_build_object('ok',false,'error','confirmation_authorization_conflict');
    end if;
  end if;

  return jsonb_build_object(
    'ok',true,'authorized',true,
    'action',v_contract.action,'rpc',v_contract.rpc,'risk',v_contract.risk,
    'permission_key',v_contract.permission_key,'scope_type',v_contract.scope_type,
    'classification',v_contract.classification,
    'confirmation_required',v_contract.confirmation_required,
    'execution_ready',true,
    'confirmation_consumed',true,
    'confirmation_id',v_confirmation.confirmation_id,
    'action_digest',v_confirmation.action_digest,
    'execution_idempotency_key',v_confirmation.execution_idempotency_key,
    'execution_authorization_replayed',v_authorization_replay,
    'execution_authorized_at',v_confirmation.execution_authorized_at,
    'session_id',v_session_id,'teacher_id',v_sess.teacher_id,'school_id',v_sess.school_id
  );
exception when others then
  return jsonb_build_object('ok',false,'error','execution_authorization_failed');
end;
$function$;

revoke all on function public.rpc_ai_execution_authorize(text,text,text,text,text,bigint,boolean) from public,anon,authenticated;
grant execute on function public.rpc_ai_execution_authorize(text,text,text,text,text,bigint,boolean) to anon,authenticated;

revoke all on function public.rpc_ai_execution_authorize(text,text,text,text,text,bigint,boolean,text,text,text) from public,anon,authenticated;
grant execute on function public.rpc_ai_execution_authorize(text,text,text,text,text,bigint,boolean,text,text,text) to anon,authenticated;

notify pgrst, 'reload schema';
