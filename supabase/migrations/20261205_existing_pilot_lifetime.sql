-- Approved: permanent free Pro access for the 9 existing pilot accounts.
-- New accounts retain the existing server-created 30-day trial.
-- Run once in Supabase SQL Editor. Safe to rerun.
begin;

lock table public.subscriptions in share row exclusive mode;

create table if not exists public.cf_access_migrations (
  migration_key text primary key,
  applied_at timestamptz not null default now(),
  affected_accounts integer not null
);
alter table public.cf_access_migrations enable row level security;
revoke all on public.cf_access_migrations from public, anon, authenticated;

alter table public.subscriptions
  add column if not exists lifetime_free boolean not null default false;

-- Explicitly prevent client writes to this new entitlement flag.
revoke insert (lifetime_free), update (lifetime_free)
  on public.subscriptions from public, anon, authenticated;

do $migration$
declare
  eligible integer;
  changed integer;
begin
  if exists (
    select 1 from public.cf_access_migrations
    where migration_key = '20261205_existing_pilot_lifetime'
  ) then
    return;
  end if;

  -- Fixed cutoff and original expired-trial cohort prevent future signups
  -- from being included, even when this migration is first run later.
  select count(*) into eligible
  from public.subscriptions s
  join auth.users u on u.id = s.user_id
  where u.created_at < timestamptz '2026-12-02 00:00:00+00'
    and s.plan = 'trial'
    and s.status = 'active'
    and s.trial_start <= timestamptz '2026-11-02 15:33:00+00'
    and s.paddle_subscription_id is null;

  if eligible <> 9 then
    raise exception 'Expected 9 existing pilot accounts, found %. No changes applied; review account cohort.', eligible;
  end if;

  update public.subscriptions s
  set lifetime_free = true, plan = 'pro', status = 'active'
  from auth.users u
  where u.id = s.user_id
    and u.created_at < timestamptz '2026-12-02 00:00:00+00'
    and s.plan = 'trial'
    and s.status = 'active'
    and s.trial_start <= timestamptz '2026-11-02 15:33:00+00'
    and s.paddle_subscription_id is null;

  get diagnostics changed = row_count;
  if changed <> 9 then
    raise exception 'Unexpected update count: %. Transaction rolled back.', changed;
  end if;

  insert into public.cf_access_migrations(migration_key, affected_accounts)
  values ('20261205_existing_pilot_lifetime', changed);
end;
$migration$;

commit;

select
  (select affected_accounts from public.cf_access_migrations
   where migration_key='20261205_existing_pilot_lifetime') as accounts_granted,
  count(*) filter (where lifetime_free and plan='pro' and status='active') as lifetime_accounts_active,
  not has_column_privilege('authenticated','public.subscriptions','lifetime_free','UPDATE') as client_cannot_change_lifetime
from public.subscriptions;
