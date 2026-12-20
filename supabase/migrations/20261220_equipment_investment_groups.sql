-- Existing equipment remains under the General investment group.
alter table public.equipment_plans
  add column if not exists group_name text not null default 'כללי';

alter table public.equipment_plans
  add constraint equipment_plans_group_name_length
  check (char_length(trim(group_name)) between 1 and 80);
