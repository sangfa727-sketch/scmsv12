-- DCC persistence foundation.
-- Repository-only migration: do NOT apply to production until the separate release gate is approved.
-- No operator is provisioned and no action is enabled by this migration.

begin;

create schema if not exists dcc_private;
revoke all on schema dcc_private from public, anon, authenticated;
grant usage on schema dcc_private to service_role;

create table dcc_private.operator_grants (
  id uuid primary key default gen_random_uuid(),
  auth_user_id uuid not null unique references auth.users(id) on delete restrict,
  status text not null default 'pending'
    check (status in ('pending', 'active', 'disabled', 'revoked')),
  scope_type text not null default 'platform'
    check (scope_type in ('platform', 'schools')),
  school_ids text[] not null default '{}',
  capabilities text[] not null default '{}',
  provisioned_by uuid references auth.users(id) on delete restrict,
  provisioned_at timestamptz,
  revoked_at timestamptz,
  revocation_reason text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check ((scope_type = 'platform' and cardinality(school_ids) = 0)
      or (scope_type = 'schools' and cardinality(school_ids) > 0)),
  check ((status = 'active' and provisioned_at is not null and revoked_at is null)
      or status <> 'active'),
  check ((status = 'revoked' and revoked_at is not null)
      or status <> 'revoked'),
  check (revocation_reason is null or length(revocation_reason) <= 1000)
);

create table dcc_private.approvals (
  id uuid primary key default gen_random_uuid(),
  action_id text not null check (length(action_id) between 1 and 160),
  target_type text not null check (length(target_type) between 1 and 100),
  target_id text not null check (length(target_id) between 1 and 256),
  target_school_id text,
  intent_sha256 text not null check (intent_sha256 ~ '^[0-9a-f]{64}$'),
  requested_by uuid not null references dcc_private.operator_grants(auth_user_id) on delete restrict,
  approved_by uuid references dcc_private.operator_grants(auth_user_id) on delete restrict,
  status text not null default 'pending'
    check (status in ('pending', 'approved', 'rejected', 'consumed', 'expired')),
  reason text not null check (length(reason) between 1 and 2000),
  requested_at timestamptz not null default now(),
  expires_at timestamptz not null,
  approved_at timestamptz,
  consumed_at timestamptz,
  created_at timestamptz not null default now(),
  check (expires_at > requested_at),
  check (approved_by is null or approved_by <> requested_by),
  check ((status = 'approved' and approved_by is not null and approved_at is not null)
      or status <> 'approved'),
  check ((status = 'consumed' and consumed_at is not null)
      or status <> 'consumed')
);

create index approvals_pending_expiry_idx
  on dcc_private.approvals (expires_at)
  where status in ('pending', 'approved');

create table dcc_private.audit_events (
  id bigint generated always as identity primary key,
  event_id uuid not null default gen_random_uuid() unique,
  actor_user_id uuid,
  action_id text not null check (length(action_id) between 1 and 160),
  target_type text,
  target_id text,
  target_school_id text,
  outcome text not null check (outcome in ('accepted', 'denied', 'succeeded', 'failed')),
  reason_code text,
  correlation_id uuid not null default gen_random_uuid(),
  approval_id uuid references dcc_private.approvals(id) on delete restrict,
  idempotency_record_id uuid,
  redacted_metadata jsonb not null default '{}'::jsonb
    check (jsonb_typeof(redacted_metadata) = 'object'),
  occurred_at timestamptz not null default now(),
  check (target_type is null or length(target_type) <= 100),
  check (target_id is null or length(target_id) <= 256),
  check (reason_code is null or length(reason_code) <= 160)
);

create index audit_events_occurred_at_idx
  on dcc_private.audit_events (occurred_at desc);
create index audit_events_actor_idx
  on dcc_private.audit_events (actor_user_id, occurred_at desc);
create index audit_events_target_idx
  on dcc_private.audit_events (target_school_id, occurred_at desc);

create table dcc_private.idempotency_records (
  id uuid primary key default gen_random_uuid(),
  operator_user_id uuid not null references dcc_private.operator_grants(auth_user_id) on delete restrict,
  action_id text not null check (length(action_id) between 1 and 160),
  idempotency_key text not null check (length(idempotency_key) between 16 and 200),
  intent_sha256 text not null check (intent_sha256 ~ '^[0-9a-f]{64}$'),
  state text not null default 'reserved'
    check (state in ('reserved', 'succeeded', 'failed')),
  correlation_id uuid not null default gen_random_uuid(),
  outcome_code text,
  redacted_result jsonb check (redacted_result is null or jsonb_typeof(redacted_result) = 'object'),
  reserved_at timestamptz not null default now(),
  completed_at timestamptz,
  expires_at timestamptz not null,
  unique (operator_user_id, action_id, idempotency_key),
  check (expires_at > reserved_at),
  check ((state = 'reserved' and completed_at is null)
      or (state in ('succeeded', 'failed') and completed_at is not null)),
  check (outcome_code is null or length(outcome_code) <= 160)
);

create index idempotency_expiry_idx
  on dcc_private.idempotency_records (expires_at);

-- No browser role receives access to these tables. A trusted server adapter is
-- still required and must load current grants, policies, targets, and approvals.
alter table dcc_private.operator_grants enable row level security;
alter table dcc_private.approvals enable row level security;
alter table dcc_private.audit_events enable row level security;
alter table dcc_private.idempotency_records enable row level security;

revoke all on all tables in schema dcc_private from public, anon, authenticated;
revoke all on all sequences in schema dcc_private from public, anon, authenticated;
grant select, insert, update, delete on all tables in schema dcc_private to service_role;
grant usage, select on all sequences in schema dcc_private to service_role;

-- Defense in depth: application code must also treat audit as append-only.
create or replace function dcc_private.reject_audit_mutation()
returns trigger
language plpgsql
set search_path = pg_catalog
as $$
begin
  raise exception 'dcc_audit_events_are_append_only'
    using errcode = '42501';
end;
$$;

revoke all on function dcc_private.reject_audit_mutation() from public, anon, authenticated;
create trigger audit_events_append_only
  before update or delete on dcc_private.audit_events
  for each row execute function dcc_private.reject_audit_mutation();

commit;
