-- Freemium entitlement and Paddle integration. Apply after 20261206.
-- Ownership policies remain unchanged. Existing lifetime accounts stay Pro.
begin;
create table public.cf_billing_state (
 user_id uuid primary key references auth.users(id),
 subscription_id text not null unique,
 plan text not null check(plan in ('basic','pro')),
 status text not null,
 provider_updated_at timestamptz not null
);
create table public.cf_checkout_sessions (
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references auth.users(id),
 plan text not null check(plan in ('basic','pro')),
 transaction_id text unique,
 consumed boolean not null default false,
 url text,
 created_at timestamptz not null default now()
);
alter table public.cf_billing_state enable row level security;
alter table public.cf_checkout_sessions enable row level security;
revoke all on public.cf_billing_state,public.cf_checkout_sessions from public,anon,authenticated;
grant all on public.cf_billing_state,public.cf_checkout_sessions to service_role;
create index on public.cf_checkout_sessions(user_id,created_at);
create or replace function public.cf_reserve_checkout(p_user uuid,p_plan text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare r public.cf_checkout_sessions;
begin
 if p_plan not in ('basic','pro') then raise exception 'Invalid plan'; end if;
 perform pg_advisory_xact_lock(hashtextextended(p_user::text,17));
 select * into r from public.cf_checkout_sessions where user_id=p_user and not consumed
 and created_at>now()-interval '24 hours' order by created_at desc limit 1;
 if found then
   if r.transaction_id is not null then return jsonb_build_object('id',r.id,'transaction_id',r.transaction_id,'plan',r.plan); end if;
   if r.created_at>now()-interval '2 minutes' then raise exception 'Checkout pending'; end if;
 end if;
 insert into public.cf_checkout_sessions(user_id,plan) values(p_user,p_plan) returning * into r;
 return jsonb_build_object('id',r.id,'plan',r.plan);
end $$;
create or replace function public.cf_sync_billing(p_user uuid,p_subscription text,p_plan text,p_status text,p_updated timestamptz)
returns void language plpgsql security definer set search_path='' as $$
begin
 if p_updated is null then raise exception 'Missing provider version'; end if;
 perform pg_advisory_xact_lock(hashtextextended(p_user::text,17));
 -- A canceled old subscription must never overwrite a newer active subscription.
 if exists(select 1 from public.cf_billing_state where user_id=p_user
 and subscription_id<>p_subscription and status in ('active','trialing','past_due','paused')) then
   raise exception 'Different active subscription';
 end if;
 insert into public.cf_billing_state(user_id,subscription_id,plan,status,provider_updated_at)
 values(p_user,p_subscription,p_plan,p_status,p_updated)
 on conflict(user_id) do update set subscription_id=excluded.subscription_id,plan=excluded.plan,
 status=excluded.status,provider_updated_at=excluded.provider_updated_at
 where excluded.provider_updated_at>public.cf_billing_state.provider_updated_at;
end $$;
revoke all on function public.cf_reserve_checkout(uuid,text),public.cf_sync_billing(uuid,text,text,text,timestamptz) from public,anon,authenticated;
grant execute on function public.cf_reserve_checkout(uuid,text),public.cf_sync_billing(uuid,text,text,text,timestamptz) to service_role;
create or replace function cf_private.resolve_plan(p_plan text,p_status text,p_trial_start timestamptz,p_lifetime boolean,p_now timestamptz)
returns text language sql immutable set search_path='' as $$
 select case when p_lifetime then 'pro'
 when p_status='active' and p_plan in ('basic','pro') then p_plan else 'free' end
$$;
create or replace function cf_private.plan_for(p_user uuid)
returns text language sql stable security definer set search_path='' as $$
 select case when p_user is null then 'unavailable'
 when exists(select 1 from public.subscriptions where user_id=p_user and lifetime_free) then 'pro'
 else coalesce((select case when b.status='active' then b.plan else 'free' end
 from public.cf_billing_state b where b.user_id=p_user),
 (select cf_private.resolve_plan(s.plan,s.status,s.trial_start,s.lifetime_free,now())
 from public.subscriptions s where s.user_id=p_user),'free') end
$$;
-- Partner coverage grants household capabilities only, never business access.
create or replace function public.cf_current_plan()
returns text language sql stable security definer set search_path='' as $$
 select case when cf_private.plan_for(auth.uid())='free' and exists(
 select 1 from public.cf_households h where auth.uid() in(h.owner_id,h.partner_id)
 and (cf_private.plan_for(h.owner_id) in ('basic','pro') or cf_private.plan_for(h.partner_id) in ('basic','pro')))
 then 'basic' else cf_private.plan_for(auth.uid()) end
$$;
create or replace function cf_private.home_entitled(p_home uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.cf_households h where h.id=p_home
 and (cf_private.plan_for(h.owner_id) in ('basic','pro') or cf_private.plan_for(h.partner_id) in ('basic','pro')))
$$;
-- Restrictive policies combine with, rather than replace, ownership policies.
-- Basic: finance/home CRUD; operations read-only. Trial/Pro: operations CRUD.
do $$
declare t text; allowed text;
begin
 foreach t in array array[
  'balance_snapshots','bank_accounts','child_savings','child_savings_log',
  'goal_deposits','goal_items','home_budgets','home_goals','home_recurring',
  'home_salaries','home_shifts','home_transactions','recurring_expenses','transactions',
  'clients','employee_events','employees','equipment_plans','event_details',
  'event_files','event_workers','google_calendar_tokens'
 ] loop
   if not exists(select 1 from pg_tables where schemaname='public' and tablename=t and rowsecurity) then
     raise exception 'Missing table or RLS disabled: %', t;
   end if;
   allowed := case
    when t='home_transactions' then '(select public.cf_current_plan()) in (''free'',''basic'',''pro'')'
    when t in ('child_savings','child_savings_log','goal_deposits','goal_items','home_budgets','home_goals','home_recurring','home_salaries','home_shifts')
      then '(select public.cf_current_plan()) in (''basic'',''pro'')'
    when t in ('bank_accounts','balance_snapshots') then '((scope = ''home'' and (select public.cf_current_plan()) in (''basic'',''pro'')) or (scope = ''business'' and (select public.cf_current_plan()) = ''pro''))'
    else '(select public.cf_current_plan()) = ''pro''' end;
   execute format('drop policy if exists cf_plan_read on public.%I',t);
   execute format('drop policy if exists cf_plan_insert on public.%I',t);
   execute format('drop policy if exists cf_plan_update on public.%I',t);
   execute format('drop policy if exists cf_plan_delete on public.%I',t);
   execute format('create policy cf_plan_read on public.%I as restrictive for select to public using (%s)',t,allowed);
   execute format('create policy cf_plan_insert on public.%I as restrictive for insert to public with check (%s)',t,allowed);
   execute format('create policy cf_plan_update on public.%I as restrictive for update to public using (%s) with check (%s)',t,allowed,allowed);
   execute format('create policy cf_plan_delete on public.%I as restrictive for delete to public using (%s)',t,allowed);
 end loop;
end $$;


-- Boundary checks fail atomically; no data rows are deleted or downgraded.
do $$ begin
 if cf_private.resolve_plan(null,null,null,false,now())<>'free'
 or cf_private.resolve_plan('trial','active',now(),false,now())<>'free'
 or cf_private.resolve_plan('pro','canceled',null,false,now())<>'free'
 or cf_private.resolve_plan('basic','active',null,false,now())<>'basic'
 or cf_private.resolve_plan('pro','active',null,false,now())<>'pro'
 or cf_private.resolve_plan(null,null,null,true,now())<>'pro'
 or cf_private.plan_for(null)<>'unavailable' then raise exception 'Freemium boundary checks failed'; end if;
 if exists(select 1 from public.subscriptions where lifetime_free and cf_private.plan_for(user_id)<>'pro') then
 raise exception 'Pilot lifetime access changed'; end if;
end $$;
commit;
