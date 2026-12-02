begin;
alter table public.cf_households add column if not exists split_enabled boolean not null default false;

create or replace function public.cf_set_split_mode(home_id uuid, enabled boolean)
returns void language plpgsql security definer set search_path='' as $$
begin
 if enabled is null then raise exception 'Mode required'; end if;
 update public.cf_households set split_enabled=enabled
 where id=home_id and auth.uid() in(owner_id,partner_id);
 if not found then raise exception 'Access denied'; end if;
end $$;
revoke all on function public.cf_set_split_mode(uuid,boolean) from public,anon;
grant execute on function public.cf_set_split_mode(uuid,boolean) to authenticated;

create or replace function public.cf_apply_split_mode()
returns trigger language plpgsql security definer set search_path='' as $$
declare h public.cf_households;
begin
 select * into h from public.cf_households where id=new.household_id for update;
 if not found then raise exception 'Household not found'; end if;
 if not h.split_enabled then
   if new.kind='settlement' then raise exception 'Enable expense splitting before recording a settlement'; end if;
   if new.kind='expense' and new.scope='shared' then
     new.owner_share_cents := case when new.paid_by=h.owner_id then new.amount_cents else 0 end;
   end if;
 end if;
 return new;
end $$;
revoke all on function public.cf_apply_split_mode() from public,anon,authenticated;
drop trigger if exists cf_apply_split_mode on public.cf_household_entries;
create trigger cf_apply_split_mode before insert on public.cf_household_entries
for each row execute function public.cf_apply_split_mode();
commit;
