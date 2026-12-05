-- Monthly annual targets, isolated per user and per household/business scope.
create table if not exists public.annual_plans (
  user_id uuid not null references auth.users(id) on delete cascade,
  scope text not null check (scope in ('home','business')),
  year integer not null check (year between 2000 and 2100),
  month integer not null check (month between 1 and 12),
  income_target numeric(14,2) not null default 0 check (income_target >= 0),
  expense_target numeric(14,2) not null default 0 check (expense_target >= 0),
  primary key (user_id,scope,year,month)
);
alter table public.annual_plans enable row level security;
revoke all on public.annual_plans from public,anon;
grant select,insert,update on public.annual_plans to authenticated;
create policy annual_plans_read on public.annual_plans for select to authenticated
  using (user_id = (select auth.uid()) and
    ((scope = 'home' and (select public.cf_current_plan()) in ('basic','pro')) or
     (scope = 'business' and (select public.cf_current_plan()) = 'pro')));
create policy annual_plans_insert on public.annual_plans for insert to authenticated
  with check (user_id = (select auth.uid()) and
    ((scope = 'home' and (select public.cf_current_plan()) in ('basic','pro')) or
     (scope = 'business' and (select public.cf_current_plan()) = 'pro')));
create policy annual_plans_update on public.annual_plans for update to authenticated
  using (user_id = (select auth.uid()) and
    ((scope = 'home' and (select public.cf_current_plan()) in ('basic','pro')) or
     (scope = 'business' and (select public.cf_current_plan()) = 'pro')))
  with check (user_id = (select auth.uid()) and
    ((scope = 'home' and (select public.cf_current_plan()) in ('basic','pro')) or
     (scope = 'business' and (select public.cf_current_plan()) = 'pro')));
