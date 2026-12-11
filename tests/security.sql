-- بيتنا SQL security smoke test
-- Run against a disposable Supabase project after supabase/schema.sql:
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f tests/security.sql
-- It is deliberately data-free: it verifies the deployed structure and grants
-- without needing a real household or a service-role token.

do $$
declare
  ledger_oid oid := 'public.ledger_entries'::regclass;
  ledger_insert boolean;
  ledger_update boolean;
  ledger_delete boolean;
  rpc_names text[] := array['create_household','preview_pairing_code','request_join','decide_join','regenerate_pairing_code','request_unlink'];
  rpc_name text;
begin
  if ledger_oid is null then raise exception 'ledger_entries table is missing'; end if;
  if not exists (select 1 from pg_class where oid=ledger_oid and relrowsecurity) then raise exception 'ledger_entries RLS is disabled'; end if;
  if not exists (select 1 from pg_trigger where tgrelid=ledger_oid and tgname='ledger_no_update') then raise exception 'append-only trigger is missing'; end if;
  if not exists (select 1 from pg_indexes where schemaname='public' and tablename='ledger_entries' and indexname='ledger_one_reversal_per_entry') then raise exception 'reversal uniqueness is missing'; end if;

  ledger_insert := has_table_privilege('authenticated', 'public.ledger_entries', 'INSERT');
  ledger_update := has_table_privilege('authenticated', 'public.ledger_entries', 'UPDATE');
  ledger_delete := has_table_privilege('authenticated', 'public.ledger_entries', 'DELETE');
  if not ledger_insert then raise exception 'authenticated cannot append ledger rows'; end if;
  if ledger_update or ledger_delete then raise exception 'authenticated can mutate the append-only ledger'; end if;

  foreach rpc_name in array rpc_names loop
    if not exists (select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and p.proname=rpc_name) then
      raise exception 'required RPC is missing: %', rpc_name;
    end if;
  end loop;

  if not exists (select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and p.proname='server_time') then raise exception 'server_time is missing'; end if;
  if not exists (select 1 from pg_views where schemaname='public' and viewname='v_active_entries') then raise exception 'active ledger view is missing'; end if;
  if not exists (select 1 from pg_policies where schemaname='public' and tablename='ledger_entries' and policyname='ledger_insert') then raise exception 'ledger insert policy is missing'; end if;
  if not exists (select 1 from pg_policies where schemaname='public' and tablename='pairing_codes' and policyname='pairing_codes_select') then raise exception 'pairing code policy is missing'; end if;
end $$;
