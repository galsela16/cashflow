-- Server entitlement gates. Existing ownership/privacy policies remain in force.
-- Requires 20261205_existing_pilot_lifetime.sql. Entire migration is atomic.
begin;
create schema if not exists cf_private;
revoke all on schema cf_private from public, anon, authenticated;

create or replace function cf_private.resolve_plan(
 p_plan text, p_status text, p_trial_start timestamptz,
 p_lifetime boolean, p_now timestamptz
) returns text language sql immutable set search_path='' as $$
 select case
   when p_lifetime is true then 'pro'
   when p_status is distinct from 'active' then 'expired'
   when p_plan in ('basic','pro') then p_plan
   when p_plan='trial' and p_trial_start<=p_now
     and p_trial_start+interval '720 hours'>p_now then 'trial'
   else 'expired' end
$$;
create or replace function cf_private.plan_for(p_user uuid)
returns text language sql stable security definer set search_path='' as $$
 select coalesce((
   select cf_private.resolve_plan(s.plan,s.status,s.trial_start,s.lifetime_free,now())
   from public.subscriptions s where s.user_id=p_user
 ),'expired')
$$;
create or replace function public.cf_current_plan()
returns text language sql stable security definer set search_path='' as $$
 select cf_private.plan_for(auth.uid())
$$;
create or replace function cf_private.home_entitled(p_home uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.cf_households h where h.id=p_home
   and (cf_private.plan_for(h.owner_id) in ('trial','basic','pro')
     or cf_private.plan_for(h.partner_id) in ('trial','basic','pro')))
$$;
create or replace function public.cf_can_use_household(p_home uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and exists(
   select 1 from public.cf_households h where h.id=p_home
   and auth.uid() in(h.owner_id,h.partner_id)
   and cf_private.home_entitled(h.id))
$$;
revoke all on function cf_private.resolve_plan(text,text,timestamptz,boolean,timestamptz),
 cf_private.plan_for(uuid),cf_private.home_entitled(uuid) from public,anon,authenticated;
revoke all on function public.cf_current_plan(),public.cf_can_use_household(uuid) from public;
grant execute on function public.cf_current_plan(),public.cf_can_use_household(uuid) to anon,authenticated;

-- Abort before enabling restrictions if the approved pilot access is missing.
do $$
begin
 if not exists(select 1 from public.cf_access_migrations
   where migration_key='20261205_existing_pilot_lifetime' and affected_accounts=9) then
   raise exception 'Apply the approved pilot lifetime migration first';
 end if;
 if exists(select 1 from public.subscriptions where lifetime_free
    and cf_private.plan_for(user_id)<>'pro') then
   raise exception 'Lifetime access verification failed';
 end if;
 -- Boundary and status tests run inside the same transaction.
 if cf_private.resolve_plan('trial','active','2026-12-02 12:00+00',false,'2026-12-02 12:00+00')<>'trial'
 or cf_private.resolve_plan('trial','active','2026-11-02 12:00+00',false,'2026-12-02 12:00+00')<>'expired'
 or cf_private.resolve_plan('trial','active',null,false,now())<>'expired'
 or cf_private.resolve_plan('trial','active',now()+interval '1 day',false,now())<>'expired'
 or cf_private.resolve_plan('pro','canceled',null,false,now())<>'expired'
 or cf_private.resolve_plan('basic','active',null,false,now())<>'basic'
 or cf_private.resolve_plan('pro','active',null,false,now())<>'pro'
 or cf_private.resolve_plan('unexpected','active',null,false,now())<>'expired'
 or cf_private.resolve_plan(null,null,null,true,now())<>'pro'
 or cf_private.plan_for(null)<>'expired' then
   raise exception 'Entitlement boundary tests failed';
 end if;
end $$;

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
   allowed := case when t in ('clients','employee_events','employees','equipment_plans',
     'event_details','event_files','event_workers','google_calendar_tokens')
     then '(select public.cf_current_plan()) in (''trial'',''pro'')'
     else '(select public.cf_current_plan()) in (''trial'',''basic'',''pro'')' end;
   execute format('drop policy if exists cf_plan_read on public.%I',t);
   execute format('drop policy if exists cf_plan_insert on public.%I',t);
   execute format('drop policy if exists cf_plan_update on public.%I',t);
   execute format('drop policy if exists cf_plan_delete on public.%I',t);
   execute format('create policy cf_plan_read on public.%I as restrictive for select to public using (%s)',t,
     case when t='google_calendar_tokens' then allowed
       else '(select public.cf_current_plan()) in (''trial'',''basic'',''pro'')' end);
   execute format('create policy cf_plan_insert on public.%I as restrictive for insert to public with check (%s)',t,allowed);
   execute format('create policy cf_plan_update on public.%I as restrictive for update to public using (%s) with check (%s)',t,allowed,allowed);
   execute format('create policy cf_plan_delete on public.%I as restrictive for delete to public using (%s)',t,allowed);
 end loop;
end $$;

-- Keep household metadata readable for membership and renewal UI.
-- Financial rows retain the existing shared/personal privacy checks.
drop policy if exists cf_plan_household_entries on public.cf_household_entries;
create policy cf_plan_household_entries on public.cf_household_entries
 as restrictive for all to public
 using(public.cf_can_use_household(household_id))
 with check(public.cf_can_use_household(household_id));

create or replace function public.cf_create_home(home_name text) returns uuid
language plpgsql security definer set search_path='' as $$
declare hid uuid;
begin
 if public.cf_current_plan() not in ('trial','basic','pro') then raise exception 'נדרש מנוי פעיל ליצירת בית' using errcode='42501'; end if;
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 perform pg_advisory_xact_lock(hashtextextended(auth.uid()::text,0));
 if exists(select 1 from public.cf_households where auth.uid() in(owner_id,partner_id)) then
 raise exception 'Already a household member'; end if;
 insert into public.cf_households(name,owner_id) values(trim(home_name),auth.uid()) returning id into hid;
 return hid;
end $$;
create or replace function public.cf_invite_partner(home_id uuid) returns uuid
language plpgsql security definer set search_path='' as $$
declare code uuid;
begin
 if not public.cf_can_use_household(home_id) then raise exception 'נדרש מנוי פעיל לבית המשותף' using errcode='42501'; end if;
 perform 1 from public.cf_households where id=home_id and owner_id=auth.uid() and partner_id is null for update;
 if not found then raise exception 'Invitation unavailable'; end if;
 insert into public.cf_household_invites(household_id) values(home_id)
 on conflict(household_id) do update set token=gen_random_uuid(),expires_at=now()+interval '2 days'
 returning token into code;
 return code;
end $$;
create or replace function public.cf_join_home(invite_token uuid) returns uuid
language plpgsql security definer set search_path='' as $$
declare hid uuid;
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 perform pg_advisory_xact_lock(hashtextextended(auth.uid()::text,0));
 if exists(select 1 from public.cf_households where auth.uid() in(owner_id,partner_id)) then
 raise exception 'Already a household member'; end if;
 select household_id into hid from public.cf_household_invites
 where token=invite_token and expires_at>now();
 if hid is null then raise exception 'Invalid or expired invitation'; end if;
 -- Invite possession is validated before testing household coverage.
 if not cf_private.home_entitled(hid)
   and public.cf_current_plan() not in ('trial','basic','pro') then
   raise exception 'נדרש מנוי פעיל לבית המשותף' using errcode='42501';
 end if;
 -- Same lock order as invitation rotation.
 perform 1 from public.cf_households where id=hid for update;
 perform 1 from public.cf_household_invites where household_id=hid and token=invite_token and expires_at>now() for update;
 if not found then raise exception 'Invalid or expired invitation'; end if;
 update public.cf_households set partner_id=auth.uid() where id=hid and partner_id is null and owner_id<>auth.uid();
 if not found then raise exception 'Household full'; end if;
 delete from public.cf_household_invites where household_id=hid;
 return hid;
end $$;
create or replace function public.cf_add_home_entry(home_id uuid, entry_kind text, entry_scope text,
 entry_description text, entry_category text, cents bigint, payer uuid, owner_cents bigint, entry_date date)
returns uuid language plpgsql security definer set search_path='' as $$
declare h public.cf_households; eid uuid;
begin
 if not public.cf_can_use_household(home_id) then raise exception 'נדרש מנוי פעיל לבית המשותף' using errcode='42501'; end if;
 select * into h from public.cf_households where id=home_id and auth.uid() in(owner_id,partner_id) for update;
 if not found then raise exception 'Access denied'; end if;
 if payer is null or (payer<>h.owner_id and payer is distinct from h.partner_id) then raise exception 'Invalid payer'; end if;
 if entry_scope='personal' and payer<>auth.uid() then raise exception 'Personal entry must belong to author'; end if;
 if entry_kind='settlement' and (entry_scope<>'shared' or h.partner_id is null or payer<>auth.uid()) then
 raise exception 'Invalid settlement'; end if;
 if entry_kind='expense' and entry_scope='shared' and h.partner_id is null and owner_cents<>cents then
 raise exception 'Invite a partner before splitting'; end if;
 insert into public.cf_household_entries(household_id,created_by,kind,scope,description,category,
 amount_cents,paid_by,owner_share_cents,occurred_on)
 values(home_id,auth.uid(),entry_kind,entry_scope,trim(entry_description),left(entry_category,80),cents,payer,owner_cents,entry_date)
 returning id into eid;
 return eid;
end $$;
create or replace function public.cf_set_split_mode(home_id uuid, enabled boolean)
returns void language plpgsql security definer set search_path='' as $$
begin
 if not public.cf_can_use_household(home_id) then raise exception 'נדרש מנוי פעיל לבית המשותף' using errcode='42501'; end if;
 if enabled is null then raise exception 'Mode required'; end if;
 update public.cf_households set split_enabled=enabled
 where id=home_id and auth.uid() in(owner_id,partner_id);
 if not found then raise exception 'Access denied'; end if;
end $$;
revoke all on function public.cf_create_home(text),public.cf_invite_partner(uuid),
 public.cf_join_home(uuid),public.cf_add_home_entry(uuid,text,text,text,text,bigint,uuid,bigint,date),
 public.cf_set_split_mode(uuid,boolean) from public,anon;
grant execute on function public.cf_create_home(text),public.cf_invite_partner(uuid),
 public.cf_join_home(uuid),public.cf_add_home_entry(uuid,text,text,text,text,bigint,uuid,bigint,date),
 public.cf_set_split_mode(uuid,boolean) to authenticated;
-- Verify the complete policy set before committing any restriction.
do $$
begin
 if (select count(*) from pg_policies where schemaname='public'
   and policyname in ('cf_plan_read','cf_plan_insert','cf_plan_update','cf_plan_delete',
     'cf_plan_household_entries') and permissive='RESTRICTIVE') <> 89 then
   raise exception 'Incomplete entitlement policy set; rolled back';
 end if;
 if has_function_privilege('authenticated','cf_private.plan_for(uuid)','EXECUTE')
   or has_function_privilege('anon','cf_private.plan_for(uuid)','EXECUTE') then
   raise exception 'Internal entitlement lookup must not be callable by clients';
 end if;
end $$;
commit;

select
 (select count(*) from pg_policies where schemaname='public'
   and policyname in ('cf_plan_read','cf_plan_insert','cf_plan_update','cf_plan_delete',
     'cf_plan_household_entries') and permissive='RESTRICTIVE') as entitlement_policies,
 (select count(*) from public.subscriptions
   where lifetime_free and cf_private.plan_for(user_id)='pro') as lifetime_accounts_active,
 not has_function_privilege('authenticated','cf_private.plan_for(uuid)','EXECUTE') as internal_lookup_protected;

