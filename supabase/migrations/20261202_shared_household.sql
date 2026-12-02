-- Shared household pilot. Apply to staging first; does not modify legacy tables.
begin;
create table public.cf_households (
 id uuid primary key default gen_random_uuid(),
 name text not null check(length(name) between 1 and 80),
 owner_id uuid not null references auth.users(id),
 partner_id uuid references auth.users(id),
 check(owner_id is distinct from partner_id)
);
create table public.cf_household_invites (
 household_id uuid primary key references public.cf_households(id) on delete cascade,
 token uuid not null unique default gen_random_uuid(),
 expires_at timestamptz not null default now()+interval '2 days'
);
create table public.cf_household_entries (
 id uuid primary key default gen_random_uuid(),
 household_id uuid not null references public.cf_households(id),
 created_by uuid not null references auth.users(id),
 kind text not null check(kind in ('income','expense','settlement')),
 scope text not null check(scope in ('shared','personal')),
 description text not null check(length(description) between 1 and 200),
 category text not null default '',
 amount_cents bigint not null check(amount_cents between 1 and 10000000000),
 paid_by uuid not null references auth.users(id),
 owner_share_cents bigint not null check(owner_share_cents>=0 and owner_share_cents<=amount_cents),
 occurred_on date not null,
 created_at timestamptz not null default now()
);
create index on public.cf_household_entries(household_id,occurred_on);
alter table public.cf_households enable row level security;
alter table public.cf_household_invites enable row level security;
alter table public.cf_household_entries enable row level security;
revoke all on public.cf_households,public.cf_household_invites,public.cf_household_entries from anon,authenticated;
grant select on public.cf_households,public.cf_household_entries to authenticated;
grant delete on public.cf_household_entries to authenticated;
create policy household_read on public.cf_households for select to authenticated
 using(auth.uid() in (owner_id,partner_id));
create policy entry_read on public.cf_household_entries for select to authenticated
 using((scope='shared' or created_by=auth.uid()) and exists(
 select 1 from public.cf_households h where h.id=household_id and auth.uid() in(h.owner_id,h.partner_id)));
create policy entry_delete on public.cf_household_entries for delete to authenticated
 using(created_by=auth.uid() and exists(select 1 from public.cf_households h
 where h.id=household_id and auth.uid() in(h.owner_id,h.partner_id)));

create function public.cf_create_home(home_name text) returns uuid
language plpgsql security definer set search_path='' as $$
declare hid uuid;
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 perform pg_advisory_xact_lock(hashtextextended(auth.uid()::text,0));
 if exists(select 1 from public.cf_households where auth.uid() in(owner_id,partner_id)) then
 raise exception 'Already a household member'; end if;
 insert into public.cf_households(name,owner_id) values(trim(home_name),auth.uid()) returning id into hid;
 return hid;
end $$;

create function public.cf_invite_partner(home_id uuid) returns uuid
language plpgsql security definer set search_path='' as $$
declare code uuid;
begin
 perform 1 from public.cf_households where id=home_id and owner_id=auth.uid() and partner_id is null for update;
 if not found then raise exception 'Invitation unavailable'; end if;
 insert into public.cf_household_invites(household_id) values(home_id)
 on conflict(household_id) do update set token=gen_random_uuid(),expires_at=now()+interval '2 days'
 returning token into code;
 return code;
end $$;

create function public.cf_join_home(invite_token uuid) returns uuid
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
 -- Same lock order as invitation rotation.
 perform 1 from public.cf_households where id=hid for update;
 perform 1 from public.cf_household_invites where household_id=hid and token=invite_token and expires_at>now() for update;
 if not found then raise exception 'Invalid or expired invitation'; end if;
 update public.cf_households set partner_id=auth.uid() where id=hid and partner_id is null and owner_id<>auth.uid();
 if not found then raise exception 'Household full'; end if;
 delete from public.cf_household_invites where household_id=hid;
 return hid;
end $$;

create function public.cf_add_home_entry(home_id uuid, entry_kind text, entry_scope text,
 entry_description text, entry_category text, cents bigint, payer uuid, owner_cents bigint, entry_date date)
returns uuid language plpgsql security definer set search_path='' as $$
declare h public.cf_households; eid uuid;
begin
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
revoke all on function public.cf_create_home(text),public.cf_invite_partner(uuid),
 public.cf_join_home(uuid),public.cf_add_home_entry(uuid,text,text,text,text,bigint,uuid,bigint,date) from public,anon;
grant execute on function public.cf_create_home(text),public.cf_invite_partner(uuid),
 public.cf_join_home(uuid),public.cf_add_home_entry(uuid,text,text,text,text,bigint,uuid,bigint,date) to authenticated;
commit;
