-- SCMS v12 AI execution completion terminal-state guard.
-- Source-only migration. Do not deploy to live Supabase without explicit approval.
-- A completion may transition only reserved -> completed/failed. Terminal rows are immutable.

create or replace function public.rpc_ai_execution_complete(
  p_session_token text,
  p_idempotency_key text,
  p_result jsonb,
  p_success boolean
) returns jsonb
language plpgsql
security definer
set search_path = public, private, pg_temp
as $function$
declare
  v_sess record;
  v_row record;
begin
  if nullif(trim(p_session_token), '') is null
     or nullif(trim(p_idempotency_key), '') is null
     or p_success is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_completion_contract');
  end if;

  select s.session_id, s.teacher_id, s.school_id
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

  -- The status predicate is the concurrency gate. Concurrent callers serialize
  -- on the row; only the first caller can transition a reserved row.
  update private.ai_execution_idempotency
     set status = case when p_success then 'completed' else 'failed' end,
         result = p_result,
         completed_at = now()
   where idempotency_key = trim(p_idempotency_key)
     and session_id = v_sess.session_id
     and school_id = v_sess.school_id
     and teacher_id = v_sess.teacher_id
     and status = 'reserved'
   returning * into v_row;

  if v_row is not null then
    return jsonb_build_object(
      'ok', true,
      'status', v_row.status,
      'replayed', false,
      'correlation_id', v_row.correlation_id,
      'idempotency_key', v_row.idempotency_key,
      'result', v_row.result
    );
  end if;

  -- If the row is already terminal, return the original result without
  -- replacing it. Identity-bound lookup prevents cross-session/school leakage.
  select *
    into v_row
    from private.ai_execution_idempotency
   where idempotency_key = trim(p_idempotency_key)
     and session_id = v_sess.session_id
     and school_id = v_sess.school_id
     and teacher_id = v_sess.teacher_id
   limit 1;

  if v_row is null then
    return jsonb_build_object('ok', false, 'error', 'idempotency_not_found');
  end if;

  if v_row.status in ('completed', 'failed') then
    return jsonb_build_object(
      'ok', true,
      'status', 'replayed',
      'terminal_status', v_row.status,
      'replayed', true,
      'correlation_id', v_row.correlation_id,
      'idempotency_key', v_row.idempotency_key,
      'result', v_row.result
    );
  end if;

  -- A matching non-terminal row that could not be transitioned is not treated
  -- as success. Fail closed and let the caller retry/inspect safely.
  return jsonb_build_object('ok', false, 'error', 'completion_state_conflict');
exception when others then
  return jsonb_build_object('ok', false, 'error', 'idempotency_complete_failed');
end;
$function$;

revoke all on function public.rpc_ai_execution_complete(text, text, jsonb, boolean)
  from public, anon, authenticated;
grant execute on function public.rpc_ai_execution_complete(text, text, jsonb, boolean)
  to anon, authenticated;
