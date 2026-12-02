-- CashflowHQ: read-only preflight before server-side subscription enforcement.
-- Returns metadata and aggregate counts only; no emails, tokens or payment IDs.
select jsonb_pretty(jsonb_build_object(
  'subscription_columns', (
    select coalesce(jsonb_agg(jsonb_build_object(
      'name', column_name, 'type', data_type, 'nullable', is_nullable,
      'default', column_default) order by ordinal_position), '[]'::jsonb)
    from information_schema.columns
    where table_schema='public' and table_name='subscriptions'
  ),
  'subscription_constraints', (
    select coalesce(jsonb_agg(jsonb_build_object(
      'name', conname, 'definition', pg_get_constraintdef(oid))), '[]'::jsonb)
    from pg_constraint where conrelid='public.subscriptions'::regclass
  ),
  'subscription_summary', (
    select coalesce(jsonb_agg(to_jsonb(s)), '[]'::jsonb)
    from (
      select plan, status, count(*) as accounts,
        count(*) filter(where plan='trial' and trial_start is null) as missing_trial_start,
        count(*) filter(where plan='trial' and trial_start + interval '30 days' <= now()) as expired_trials
      from public.subscriptions group by plan,status
    ) s
  ),
  'users_without_subscription', (
    select count(*) from auth.users u
    where not exists(select 1 from public.subscriptions s where s.user_id=u.id)
  ),
  'duplicate_subscription_users', (
    select count(*) from (select user_id from public.subscriptions group by user_id having count(*)>1) d
  ),
  'tables', (
    select coalesce(jsonb_agg(jsonb_build_object('name',tablename,'rls',rowsecurity) order by tablename),'[]'::jsonb)
    from pg_tables where schemaname='public'
  ),
  'policies', (
    select coalesce(jsonb_agg(jsonb_build_object(
      'table',tablename,'name',policyname,'mode',permissive,
      'roles',roles,'command',cmd,'using',qual,'check',with_check)
      order by tablename,policyname),'[]'::jsonb)
    from pg_policies where schemaname='public'
  ),
  'subscription_grants', (
    select coalesce(jsonb_agg(to_jsonb(g)), '[]'::jsonb)
    from (
      select grantee,privilege_type from information_schema.table_privileges
      where table_schema='public' and table_name='subscriptions'
      and grantee in ('anon','authenticated','PUBLIC')
    ) g
  ),
  'triggers', (
    select coalesce(jsonb_agg(jsonb_build_object(
      'schema', n.nspname, 'table', c.relname, 'name', t.tgname,
      'definition', pg_get_triggerdef(t.oid),
      'function', p.proname,
      'function_definition', pg_get_functiondef(p.oid))), '[]'::jsonb)
    from pg_trigger t
    join pg_class c on c.oid=t.tgrelid
    join pg_namespace n on n.oid=c.relnamespace
    join pg_proc p on p.oid=t.tgfoid
    where not t.tgisinternal and
      ((n.nspname='auth' and c.relname='users') or
       (n.nspname='public' and c.relname='subscriptions'))
  ),
  'public_definer_functions', (
    select coalesce(jsonb_agg(jsonb_build_object(
      'name',p.proname, 'arguments',pg_get_function_identity_arguments(p.oid),
      'authenticated_execute',has_function_privilege('authenticated',p.oid,'EXECUTE'),
      'anonymous_execute',has_function_privilege('anon',p.oid,'EXECUTE'))
      order by p.proname),'[]'::jsonb)
    from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.prosecdef
  )
)) as subscription_preflight;
