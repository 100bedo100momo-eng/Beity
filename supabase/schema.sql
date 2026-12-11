-- =====================================================================
-- بيتنا — schema.sql (Supabase / Postgres 15+)
-- شغّله مرة واحدة في SQL Editor. فعّل pg_cron من Database > Extensions.
-- المبالغ كلها بالقروش. الدفتر append-only، والواجهة لا تعتمد على RLS وحدها.
-- =====================================================================
create extension if not exists pgcrypto with schema extensions;
create extension if not exists "uuid-ossp" with schema extensions;

create type public.entry_type as enum ('deposit','expense','settlement','reversal','goal_deposit','goal_withdrawal');
create type public.payer_source as enum ('fund','own_pocket');
create type public.bill_status as enum ('pending','paid','skipped');
create type public.household_status as enum ('pending','active','closed');
create type public.request_status as enum ('pending','approved','rejected','cancelled','executed');

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null check (char_length(display_name) between 1 and 40),
  avatar_key text not null default 'a1',
  locale text not null default 'ar' check (locale in ('ar','en')),
  theme text not null default 'system' check (theme in ('light','dark','system')),
  digits text not null default 'latin' check (digits in ('latin','arabic')),
  hide_amounts_in_push boolean not null default false,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table public.households (
  id uuid primary key default gen_random_uuid(), name text not null default 'بيتنا' check (char_length(name) between 1 and 40),
  status public.household_status not null default 'pending', currency text not null default 'EGP', timezone text not null default 'Africa/Cairo',
  large_amount_minor bigint not null default 500000 check (large_amount_minor > 0), created_by uuid not null references auth.users(id),
  created_at timestamptz not null default now(), closed_at timestamptz
);
create table public.memberships (
  id uuid primary key default gen_random_uuid(), user_id uuid not null references auth.users(id) on delete cascade,
  household_id uuid not null references public.households(id) on delete cascade, color_slot smallint not null check (color_slot in (1,2)),
  joined_at timestamptz not null default now(), left_at timestamptz
);
create unique index memberships_one_active_per_user on public.memberships(user_id) where left_at is null;
create unique index memberships_one_per_slot on public.memberships(household_id,color_slot) where left_at is null;
create table public.pairing_codes (
  code text primary key check (code ~ '^[A-HJ-NP-Z2-9]{8}$'), household_id uuid not null references public.households(id) on delete cascade,
  created_by uuid not null references auth.users(id), expires_at timestamptz not null default now()+interval '24 hours', used_at timestamptz, used_by uuid references auth.users(id)
);
create table public.pairing_attempts (
  id bigint generated always as identity primary key, user_id uuid not null references auth.users(id) on delete cascade,
  attempted_at timestamptz not null default now(), success boolean not null
);
create index pairing_attempts_user_time on public.pairing_attempts(user_id,attempted_at desc);
create table public.join_requests (
  id uuid primary key default gen_random_uuid(), household_id uuid not null references public.households(id) on delete cascade,
  requester_id uuid not null references auth.users(id) on delete cascade, status public.request_status not null default 'pending',
  created_at timestamptz not null default now(), decided_at timestamptz
);
create unique index join_requests_one_pending on public.join_requests(household_id) where status='pending';
create table public.unlink_requests (
  id uuid primary key default gen_random_uuid(), household_id uuid not null references public.households(id) on delete cascade,
  requested_by uuid not null references auth.users(id), status public.request_status not null default 'pending', requested_at timestamptz not null default now(),
  execute_after timestamptz not null default now()+interval '7 days', decided_by uuid references auth.users(id), decided_at timestamptz
);
create unique index unlink_one_pending on public.unlink_requests(household_id) where status='pending';
create table public.categories (
  id uuid primary key default gen_random_uuid(), household_id uuid references public.households(id) on delete cascade,
  key text not null, name_ar text not null, name_en text, icon text not null, kind text not null default 'expense' check (kind in ('expense','income')),
  sort_order int not null default 0, is_archived boolean not null default false, unique nulls not distinct (household_id,key)
);
create table public.goals (
  id uuid primary key, household_id uuid not null references public.households(id) on delete cascade, name text not null check (char_length(name) between 1 and 60),
  icon text not null default 'goal', target_minor bigint not null check (target_minor > 0), deadline date, archived boolean not null default false,
  created_by uuid not null references auth.users(id), created_at timestamptz not null default now(), updated_at timestamptz not null default now(), version int not null default 1
);
create table public.bill_templates (
  id uuid primary key, household_id uuid not null references public.households(id) on delete cascade, name text not null check (char_length(name) between 1 and 60),
  icon text not null default 'bill', category_id uuid references public.categories(id), due_day smallint check (due_day between 1 and 31), due_last_day boolean not null default false,
  remind_days_before smallint not null default 3 check (remind_days_before between 0 and 14), estimated_amount_minor bigint check (estimated_amount_minor > 0),
  default_payer_source public.payer_source not null default 'fund', active boolean not null default true, start_period date not null check (start_period=date_trunc('month',start_period)::date),
  created_by uuid not null references auth.users(id), created_at timestamptz not null default now(), updated_at timestamptz not null default now(), version int not null default 1,
  check (due_last_day or due_day is not null)
);
create table public.bill_instances (
  id uuid primary key, template_id uuid not null references public.bill_templates(id) on delete cascade, household_id uuid not null references public.households(id) on delete cascade,
  period date not null check (period=date_trunc('month',period)::date), due_date date not null, status public.bill_status not null default 'pending', entry_id uuid,
  paid_by uuid references auth.users(id), paid_at timestamptz, created_at timestamptz not null default now(), unique(template_id,period)
);
create table public.ledger_entries (
  id uuid primary key, household_id uuid not null references public.households(id) on delete cascade, author_id uuid not null references auth.users(id),
  type public.entry_type not null, amount_minor bigint not null check (amount_minor > 0), category_id uuid references public.categories(id), note text check (char_length(note)<=500),
  payer_source public.payer_source not null default 'fund', is_exceptional boolean not null default false, is_important boolean not null default false,
  occurred_at timestamptz not null check (occurred_at>'2000-01-01'), created_at_device timestamptz not null, tz_offset_minutes smallint not null default 120,
  server_received_at timestamptz not null default now(), clock_skew_flag boolean not null default false, duplicate_flag boolean not null default false,
  reverses_entry_id uuid references public.ledger_entries(id), bill_instance_id uuid references public.bill_instances(id), goal_id uuid references public.goals(id),
  settled_user_id uuid references auth.users(id), splits jsonb, attachment_path text,
  constraint settlement_needs_user check (type<>'settlement' or settled_user_id is not null),
  constraint goal_entry_needs_goal check (type not in ('goal_deposit','goal_withdrawal') or goal_id is not null),
  constraint reversal_has_target check ((type='reversal')=(reverses_entry_id is not null))
);
create unique index ledger_one_reversal_per_entry on public.ledger_entries(reverses_entry_id) where reverses_entry_id is not null;
create index ledger_household_time on public.ledger_entries(household_id,occurred_at desc,id);
create index ledger_household_received on public.ledger_entries(household_id,server_received_at);
create index ledger_bill on public.ledger_entries(bill_instance_id) where bill_instance_id is not null;
alter table public.bill_instances add constraint bill_instances_entry_fk foreign key(entry_id) references public.ledger_entries(id);
create table public.entry_comments (
  id uuid primary key, entry_id uuid not null references public.ledger_entries(id) on delete cascade, household_id uuid not null references public.households(id) on delete cascade,
  author_id uuid not null references auth.users(id), body text not null check (char_length(body) between 1 and 500), created_at_device timestamptz not null, server_received_at timestamptz not null default now()
);
create table public.budgets (
  id uuid primary key, household_id uuid not null references public.households(id) on delete cascade, category_id uuid references public.categories(id),
  monthly_limit_minor bigint not null check (monthly_limit_minor>0), updated_at timestamptz not null default now(), version int not null default 1
);
create unique index budgets_unique on public.budgets(household_id,category_id) nulls not distinct;
create table public.notifications (
  id uuid primary key default gen_random_uuid(), household_id uuid not null references public.households(id) on delete cascade, recipient_id uuid not null references auth.users(id) on delete cascade,
  kind text not null, entry_id uuid references public.ledger_entries(id), payload jsonb not null default '{}', occurred_at timestamptz not null default now(), created_at timestamptz not null default now(), read_at timestamptz,
  dedupe_key text, unique(recipient_id,dedupe_key)
);
create index notifications_recipient on public.notifications(recipient_id,created_at desc);
create table public.push_subscriptions (
  id uuid primary key default gen_random_uuid(), user_id uuid not null references auth.users(id) on delete cascade, endpoint text not null unique,
  p256dh text not null, auth text not null, user_agent text, created_at timestamptz not null default now(), last_seen_at timestamptz not null default now()
);
create table public.audit_log (
  id bigint generated always as identity primary key, household_id uuid, actor_id uuid, table_name text not null, row_id text, action text not null, old_data jsonb, new_data jsonb, at timestamptz not null default now()
);
create index audit_household_time on public.audit_log(household_id,at desc);

create or replace function public.server_time() returns timestamptz language sql stable as $$ select now() $$;
create or replace function public.current_household_id() returns uuid language sql stable security definer set search_path=public as $$ select household_id from public.memberships where user_id=auth.uid() and left_at is null limit 1 $$;
create or replace function public.my_household_ids() returns setof uuid language sql stable security definer set search_path=public as $$ select household_id from public.memberships where user_id=auth.uid() and left_at is null $$;
create or replace function public.bill_due_date(p_due_day smallint,p_last boolean,p_period date) returns date language sql immutable as $$ select case when p_last then (p_period+interval '1 month - 1 day')::date else least(p_period+(p_due_day-1),(p_period+interval '1 month - 1 day')::date) end $$;
create or replace function public.gen_pairing_code() returns text language plpgsql volatile set search_path=public,extensions as $$ declare alphabet constant text:='ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; b bytea:=extensions.gen_random_bytes(8); c text:=''; i int; begin for i in 0..7 loop c:=c||substr(alphabet,(get_byte(b,i)%32)+1,1); end loop; return c; end $$;

create or replace function public.handle_new_user() returns trigger language plpgsql security definer set search_path=public as $$ begin insert into public.profiles(id,display_name) values(new.id,left(coalesce(nullif(trim(new.raw_user_meta_data->>'display_name'),'') ,split_part(coalesce(new.email,'مستخدم'),'@',1)),40)) on conflict(id) do nothing; return new; end $$;
create trigger on_auth_user_created after insert on auth.users for each row execute function public.handle_new_user();
create or replace function public.trg_touch_versioned() returns trigger language plpgsql as $$ begin new.updated_at:=now(); if tg_op='UPDATE' then new.version:=old.version+1; end if; return new; end $$;
create or replace function public.trg_touch_simple() returns trigger language plpgsql as $$ begin new.updated_at:=now(); return new; end $$;
create trigger touch_templates before insert or update on public.bill_templates for each row execute function public.trg_touch_versioned();
create trigger touch_budgets before insert or update on public.budgets for each row execute function public.trg_touch_versioned();
create trigger touch_goals before insert or update on public.goals for each row execute function public.trg_touch_versioned();
create trigger touch_profiles before update on public.profiles for each row execute function public.trg_touch_simple();
create or replace function public.trg_audit() returns trigger language plpgsql security definer set search_path=public as $$ declare old_json jsonb; new_json jsonb; row_json jsonb; household uuid; begin if tg_op='DELETE' then old_json:=to_jsonb(old); row_json:=old_json; elsif tg_op='UPDATE' then old_json:=to_jsonb(old); new_json:=to_jsonb(new); row_json:=new_json; else new_json:=to_jsonb(new); row_json:=new_json; end if; if tg_table_name='households' then household:=(row_json->>'id')::uuid; else household:=nullif(row_json->>'household_id','')::uuid; end if; insert into public.audit_log(household_id,actor_id,table_name,row_id,action,old_data,new_data) values(household,auth.uid(),tg_table_name,row_json->>'id',tg_op,old_json,new_json); return null; end $$;
create trigger audit_ledger after insert on public.ledger_entries for each row execute function public.trg_audit();
create trigger audit_templates after insert or update on public.bill_templates for each row execute function public.trg_audit();
create trigger audit_budgets after insert or update on public.budgets for each row execute function public.trg_audit();
create trigger audit_goals after insert or update on public.goals for each row execute function public.trg_audit();
create trigger audit_households after insert or update on public.households for each row execute function public.trg_audit();
create trigger audit_members after insert or update on public.memberships for each row execute function public.trg_audit();
create trigger audit_join after insert or update on public.join_requests for each row execute function public.trg_audit();
create trigger audit_unlink after insert or update on public.unlink_requests for each row execute function public.trg_audit();
create or replace function public.trg_bill_instance_guard() returns trigger language plpgsql as $$ begin if pg_trigger_depth()<=1 then if new.template_id<>old.template_id or new.household_id<>old.household_id or new.period<>old.period or new.due_date<>old.due_date or new.entry_id is distinct from old.entry_id then raise exception 'immutable columns' using errcode='P0001'; end if; if not(old.status in('pending','skipped') and new.status in('pending','skipped')) then raise exception 'status is managed by the ledger' using errcode='P0001'; end if; end if; return new; end $$;
create trigger bill_instance_guard before update on public.bill_instances for each row execute function public.trg_bill_instance_guard();
create or replace function public.trg_ledger_immutable() returns trigger language plpgsql as $$ begin raise exception 'ledger_entries is append-only' using errcode='P0001'; end $$;
create trigger ledger_no_update before update or delete on public.ledger_entries for each row execute function public.trg_ledger_immutable();
create or replace function public.trg_ledger_before_insert() returns trigger language plpgsql security definer set search_path=public as $$
declare original public.ledger_entries%rowtype; total bigint;
begin
  new.server_received_at:=now(); new.clock_skew_flag:=new.clock_skew_flag or (new.created_at_device>now()+interval '5 minutes');
  if new.occurred_at>now()+interval '24 hours' then raise exception 'occurred_at is in the future' using errcode='22023'; end if;
  if new.category_id is not null and not exists(select 1 from public.categories c where c.id=new.category_id and (c.household_id is null or c.household_id=new.household_id)) then raise exception 'invalid category' using errcode='22023'; end if;
  if new.type='reversal' then select * into original from public.ledger_entries where id=new.reverses_entry_id and household_id=new.household_id; if not found or original.type='reversal' then raise exception 'invalid reversal target' using errcode='22023'; end if; new.amount_minor:=original.amount_minor; new.bill_instance_id:=original.bill_instance_id; new.category_id:=original.category_id; end if;
  if new.splits is not null then select coalesce(sum((part->>'amount_minor')::bigint),0) into total from jsonb_array_elements(new.splits) part; if total<>new.amount_minor then raise exception 'splits must sum to amount' using errcode='22023'; end if; end if;
  if new.type='expense' and new.bill_instance_id is not null and exists(select 1 from public.v_active_entries a where a.bill_instance_id=new.bill_instance_id and a.type='expense') then new.duplicate_flag:=true; end if;
  return new;
end $$;
create or replace function public.trg_ledger_after_insert() returns trigger language plpgsql security definer set search_path=public as $$
declare other_user uuid; author_name text;
begin
  if new.bill_instance_id is not null then
    if new.type='expense' then update public.bill_instances set status='paid',entry_id=coalesce(entry_id,new.id),paid_by=coalesce(paid_by,new.author_id),paid_at=coalesce(paid_at,new.occurred_at) where id=new.bill_instance_id and status='pending';
    elsif new.type='reversal' then update public.bill_instances bi set status='pending',entry_id=null,paid_by=null,paid_at=null where bi.id=new.bill_instance_id and not exists(select 1 from public.v_active_entries a where a.bill_instance_id=bi.id and a.type='expense'); end if;
  end if;
  select user_id into other_user from public.memberships where household_id=new.household_id and user_id<>new.author_id and left_at is null limit 1;
  if other_user is not null then select display_name into author_name from public.profiles where id=new.author_id; insert into public.notifications(household_id,recipient_id,kind,entry_id,payload,occurred_at) values(new.household_id,other_user,case when new.type='reversal' then 'entry_reversed' else 'entry_created' end,new.id,jsonb_build_object('author_id',new.author_id,'author_name',author_name,'type',new.type,'amount_minor',new.amount_minor,'category_id',new.category_id,'note',new.note,'payer_source',new.payer_source),new.occurred_at); end if;
  return new;
end $$;
create trigger ledger_before_insert before insert on public.ledger_entries for each row execute function public.trg_ledger_before_insert();
create trigger ledger_after_insert after insert on public.ledger_entries for each row execute function public.trg_ledger_after_insert();
create or replace function public.trg_comment_notify() returns trigger language plpgsql security definer set search_path=public as $$ declare other_user uuid; begin select user_id into other_user from public.memberships where household_id=new.household_id and user_id<>new.author_id and left_at is null limit 1; if other_user is not null then insert into public.notifications(household_id,recipient_id,kind,entry_id,payload,occurred_at) values(new.household_id,other_user,'comment',new.entry_id,jsonb_build_object('author_name',(select display_name from public.profiles where id=new.author_id),'body',left(new.body,120)),new.created_at_device); end if; return new; end $$;
create trigger comment_notify after insert on public.entry_comments for each row execute function public.trg_comment_notify();

create view public.v_active_entries with(security_invoker=true) as select e.* from public.ledger_entries e where e.type<>'reversal' and not e.duplicate_flag and not exists(select 1 from public.ledger_entries r where r.reverses_entry_id=e.id);
create view public.v_household_balance with(security_invoker=true) as select household_id,
 coalesce(sum(amount_minor) filter(where type='deposit'),0)::bigint total_deposits,
 coalesce(sum(amount_minor) filter(where type='expense'),0)::bigint total_expenses,
 coalesce(sum(amount_minor) filter(where type='expense' and payer_source='fund'),0)::bigint fund_expenses,
 coalesce(sum(amount_minor) filter(where type='settlement'),0)::bigint total_settlements,
 coalesce(sum(amount_minor) filter(where type='goal_deposit'),0)::bigint goal_deposits,
 coalesce(sum(amount_minor) filter(where type='goal_withdrawal'),0)::bigint goal_withdrawals,
 (coalesce(sum(amount_minor) filter(where type='deposit'),0)-coalesce(sum(amount_minor) filter(where type='expense' and payer_source='fund'),0)-coalesce(sum(amount_minor) filter(where type='settlement'),0)-coalesce(sum(amount_minor) filter(where type='goal_deposit'),0)+coalesce(sum(amount_minor) filter(where type='goal_withdrawal'),0))::bigint fund_balance_minor from public.v_active_entries group by household_id;
create view public.v_member_dues with(security_invoker=true) as select m.household_id,m.user_id,(coalesce((select sum(a.amount_minor) from public.v_active_entries a where a.household_id=m.household_id and a.type='expense' and a.payer_source='own_pocket' and a.author_id=m.user_id),0)-coalesce((select sum(a.amount_minor) from public.v_active_entries a where a.household_id=m.household_id and a.type='settlement' and a.settled_user_id=m.user_id),0))::bigint due_minor from public.memberships m where m.left_at is null;

create or replace function public.report_month(p_month date) returns jsonb language sql stable security invoker set search_path=public as $$ with x as(select a.* from public.v_active_entries a where a.household_id=public.current_household_id() and (a.occurred_at at time zone 'Africa/Cairo')>=date_trunc('month',p_month::timestamp) and (a.occurred_at at time zone 'Africa/Cairo')<date_trunc('month',p_month::timestamp)+interval '1 month') select jsonb_build_object('by_author',coalesce((select jsonb_agg(jsonb_build_object('author_id',author_id,'deposits',coalesce(d,0),'expenses',coalesce(e,0))) from(select author_id,sum(amount_minor) filter(where type='deposit') d,sum(amount_minor) filter(where type='expense') e from x group by author_id)t),'[]'::jsonb),'by_category',coalesce((select jsonb_agg(jsonb_build_object('category_id',category_id,'total',s)) from(select category_id,sum(amount_minor) s from x where type='expense' group by category_id)c),'[]'::jsonb),'exceptional_count',(select count(*) from x where is_exceptional),'important_count',(select count(*) from x where is_important)) $$;
create or replace function public.fnv1a_hash(p_value text) returns text language plpgsql immutable strict as $$ declare h bigint:=2166136261; i integer; begin for i in 1..char_length(p_value) loop h:=mod((h # ascii(substr(p_value,i,1))) * 16777619,4294967296); end loop; return lpad(to_hex(h),8,'0'); end $$;
create or replace function public.ledger_checksum(p_month date) returns table(entries bigint,total_minor bigint,id_hash text) language sql stable security invoker set search_path=public as $$ select count(*),coalesce(sum(amount_minor),0)::bigint,public.fnv1a_hash(coalesce(string_agg(id::text,',' order by id),'')) from public.v_active_entries where household_id=public.current_household_id() and (occurred_at at time zone 'Africa/Cairo')>=date_trunc('month',p_month::timestamp) and (occurred_at at time zone 'Africa/Cairo')<date_trunc('month',p_month::timestamp)+interval '1 month' $$;

create or replace function public.create_household(p_name text default 'بيتنا') returns jsonb language plpgsql security definer set search_path=public,extensions as $$ declare uid uuid:=auth.uid(); hid uuid; code text; begin if uid is null then return jsonb_build_object('ok',false,'error','not_authenticated'); end if; if exists(select 1 from public.memberships where user_id=uid and left_at is null) then return jsonb_build_object('ok',false,'error','already_in_household'); end if; insert into public.households(name,created_by) values(coalesce(nullif(trim(p_name),''),'بيتنا'),uid) returning id into hid; insert into public.memberships(user_id,household_id,color_slot) values(uid,hid,1); code:=public.gen_pairing_code(); insert into public.pairing_codes(code,household_id,created_by) values(code,hid,uid); return jsonb_build_object('ok',true,'household_id',hid,'code',code,'expires_at',now()+interval '24 hours'); end $$;
create or replace function public.regenerate_pairing_code() returns jsonb language plpgsql security definer set search_path=public,extensions as $$ declare hid uuid:=public.current_household_id(); code text; begin if hid is null or not exists(select 1 from public.households where id=hid and status='pending') then return jsonb_build_object('ok',false,'error','not_pending'); end if; update public.pairing_codes set expires_at=now() where household_id=hid and used_at is null and expires_at>now(); code:=public.gen_pairing_code(); insert into public.pairing_codes(code,household_id,created_by) values(code,hid,auth.uid()); return jsonb_build_object('ok',true,'code',code,'expires_at',now()+interval '24 hours'); end $$;
create or replace function public.preview_pairing_code(p_code text) returns jsonb language plpgsql security definer set search_path=public,extensions as $$ declare uid uuid:=auth.uid(); fails int; pc public.pairing_codes%rowtype; owner_name text; house_name text; begin if uid is null then return jsonb_build_object('ok',false,'error','not_authenticated'); end if; select count(*) into fails from public.pairing_attempts where user_id=uid and not success and attempted_at>now()-interval '15 minutes'; if fails>=5 then return jsonb_build_object('ok',false,'error','too_many_attempts'); end if; select * into pc from public.pairing_codes where code=upper(trim(p_code)); if not found or pc.used_at is not null or pc.expires_at<now() or pc.created_by=uid or (select status from public.households where id=pc.household_id)<>'pending' then insert into public.pairing_attempts(user_id,success) values(uid,false); return jsonb_build_object('ok',false,'error','invalid_code'); end if; select display_name into owner_name from public.profiles where id=pc.created_by; select name into house_name from public.households where id=pc.household_id; return jsonb_build_object('ok',true,'owner_name',owner_name,'household_name',house_name); end $$;
create or replace function public.request_join(p_code text) returns jsonb language plpgsql security definer set search_path=public,extensions as $$ declare uid uuid:=auth.uid(); fails int; pc public.pairing_codes%rowtype; req uuid; begin if uid is null then return jsonb_build_object('ok',false,'error','not_authenticated'); end if; if exists(select 1 from public.memberships where user_id=uid and left_at is null) then return jsonb_build_object('ok',false,'error','already_in_household'); end if; select count(*) into fails from public.pairing_attempts where user_id=uid and not success and attempted_at>now()-interval '15 minutes'; if fails>=5 then return jsonb_build_object('ok',false,'error','too_many_attempts'); end if; select * into pc from public.pairing_codes where code=upper(trim(p_code)) for update; if not found or pc.used_at is not null or pc.expires_at<now() or pc.created_by=uid or (select status from public.households where id=pc.household_id)<>'pending' then insert into public.pairing_attempts(user_id,success) values(uid,false); return jsonb_build_object('ok',false,'error','invalid_code'); end if; update public.pairing_codes set used_at=now(),used_by=uid where code=pc.code; insert into public.join_requests(household_id,requester_id) values(pc.household_id,uid) returning id into req; insert into public.pairing_attempts(user_id,success) values(uid,true); insert into public.notifications(household_id,recipient_id,kind,payload) values(pc.household_id,pc.created_by,'join_request',jsonb_build_object('request_id',req,'requester_name',(select display_name from public.profiles where id=uid))); return jsonb_build_object('ok',true,'request_id',req); exception when unique_violation then return jsonb_build_object('ok',false,'error','request_already_pending'); end $$;
create or replace function public.decide_join(p_request_id uuid,p_approve boolean) returns jsonb language plpgsql security definer set search_path=public,extensions as $$ declare request_row public.join_requests%rowtype; begin select * into request_row from public.join_requests where id=p_request_id and status='pending' for update; if not found then return jsonb_build_object('ok',false,'error','not_found'); end if; if not exists(select 1 from public.memberships where user_id=auth.uid() and household_id=request_row.household_id and left_at is null) then return jsonb_build_object('ok',false,'error','not_allowed'); end if; if p_approve then insert into public.memberships(user_id,household_id,color_slot) values(request_row.requester_id,request_row.household_id,2); update public.households set status='active' where id=request_row.household_id; update public.join_requests set status='approved',decided_at=now() where id=request_row.id; else update public.join_requests set status='rejected',decided_at=now() where id=request_row.id; end if; insert into public.notifications(household_id,recipient_id,kind,payload) values(request_row.household_id,request_row.requester_id,case when p_approve then 'join_approved' else 'join_rejected' end,'{}'); return jsonb_build_object('ok',true,'approved',p_approve); exception when unique_violation then update public.join_requests set status='cancelled',decided_at=now() where id=p_request_id; return jsonb_build_object('ok',false,'error','cannot_join'); end $$;
create or replace function public.cancel_pending_household() returns jsonb language plpgsql security definer set search_path=public as $$ declare hid uuid:=public.current_household_id(); begin delete from public.households where id=hid and status='pending' and created_by=auth.uid(); return jsonb_build_object('ok',found); end $$;
create or replace function public.request_unlink() returns jsonb language plpgsql security definer set search_path=public as $$ declare hid uuid:=public.current_household_id(); other_user uuid; begin if hid is null then return jsonb_build_object('ok',false,'error','no_household');end if;insert into public.unlink_requests(household_id,requested_by) values(hid,auth.uid()) on conflict(household_id) where status='pending' do nothing;select user_id into other_user from public.memberships where household_id=hid and user_id<>auth.uid() and left_at is null;if other_user is not null then insert into public.notifications(household_id,recipient_id,kind,payload) values(hid,other_user,'unlink_requested',jsonb_build_object('by',(select display_name from public.profiles where id=auth.uid())));end if;return jsonb_build_object('ok',true);end $$;
create or replace function public.respond_unlink(p_action text) returns jsonb language plpgsql security definer set search_path=public as $$ declare hid uuid:=public.current_household_id(); request_row public.unlink_requests%rowtype; begin select * into request_row from public.unlink_requests where household_id=hid and status='pending' for update;if not found then return jsonb_build_object('ok',false,'error','not_found');end if;if p_action in('cancel','reject') then update public.unlink_requests set status=case when p_action='cancel' then 'cancelled' else 'rejected' end,decided_by=auth.uid(),decided_at=now() where id=request_row.id;elsif p_action='approve' and request_row.requested_by<>auth.uid() then update public.memberships set left_at=now() where household_id=hid and left_at is null;update public.households set status='closed',closed_at=now() where id=hid;update public.unlink_requests set status='executed',decided_by=auth.uid(),decided_at=now() where id=request_row.id;else return jsonb_build_object('ok',false,'error','not_allowed');end if;return jsonb_build_object('ok',true);end $$;

create or replace function public.generate_bill_instances() returns int language plpgsql security definer set search_path=public,extensions as $$ declare today date:=(now() at time zone 'Africa/Cairo')::date; current_period date:=date_trunc('month',now() at time zone 'Africa/Cairo')::date; period date; made int:=0; count_now int; begin foreach period in array array[current_period,(current_period+interval '1 month')::date] loop insert into public.bill_instances(id,template_id,household_id,period,due_date) select extensions.uuid_generate_v5('6f1c2a9e-3b7d-4c58-9a41-2d8e5b7c1f30'::uuid,t.id::text||'|'||to_char(period,'YYYY-MM')),t.id,t.household_id,period,public.bill_due_date(t.due_day,t.due_last_day,period) from public.bill_templates t join public.households h on h.id=t.household_id and h.status in('pending','active') where t.active and t.start_period<=period and public.bill_due_date(t.due_day,t.due_last_day,period)-t.remind_days_before<=today on conflict(template_id,period) do nothing;get diagnostics count_now=row_count;made:=made+count_now;end loop;return made;end $$;
create or replace function public.generate_bill_reminders() returns int language plpgsql security definer set search_path=public as $$ declare today date:=(now() at time zone 'Africa/Cairo')::date; count_now int; begin if extract(hour from now() at time zone 'Africa/Cairo')<9 then return 0;end if;insert into public.notifications(household_id,recipient_id,kind,payload,occurred_at,dedupe_key) select bi.household_id,m.user_id,case when bi.due_date<today then 'bill_overdue' else 'bill_due' end,jsonb_build_object('bill_instance_id',bi.id,'name',t.name,'due_date',bi.due_date,'icon',t.icon),now(),'bill:'||bi.id::text||':'||today::text from public.bill_instances bi join public.bill_templates t on t.id=bi.template_id join public.memberships m on m.household_id=bi.household_id and m.left_at is null where bi.status='pending' and bi.due_date-t.remind_days_before<=today on conflict(recipient_id,dedupe_key) do nothing;get diagnostics count_now=row_count;return count_now;end $$;
create or replace function public.execute_due_unlinks() returns int language plpgsql security definer set search_path=public as $$ declare count_now int;begin update public.memberships m set left_at=now() from public.unlink_requests u where u.household_id=m.household_id and u.status='pending' and u.execute_after<=now() and m.left_at is null;update public.households h set status='closed',closed_at=now() from public.unlink_requests u where u.household_id=h.id and u.status='pending' and u.execute_after<=now();update public.unlink_requests set status='executed',decided_at=now() where status='pending' and execute_after<=now();get diagnostics count_now=row_count;return count_now;end $$;
create or replace function public.purge_closed_households() returns int language plpgsql security definer set search_path=public as $$ declare count_now int;begin delete from public.households where status='closed' and closed_at<now()-interval '90 days';get diagnostics count_now=row_count;return count_now;end $$;

alter table public.profiles enable row level security;alter table public.households enable row level security;alter table public.memberships enable row level security;alter table public.pairing_codes enable row level security;alter table public.pairing_attempts enable row level security;alter table public.join_requests enable row level security;alter table public.unlink_requests enable row level security;alter table public.categories enable row level security;alter table public.goals enable row level security;alter table public.bill_templates enable row level security;alter table public.bill_instances enable row level security;alter table public.ledger_entries enable row level security;alter table public.entry_comments enable row level security;alter table public.budgets enable row level security;alter table public.notifications enable row level security;alter table public.push_subscriptions enable row level security;alter table public.audit_log enable row level security;
create policy profiles_select on public.profiles for select to authenticated using(id=auth.uid() or id in(select m.user_id from public.memberships m where m.household_id in(select public.my_household_ids())));
create policy profiles_update on public.profiles for update to authenticated using(id=auth.uid()) with check(id=auth.uid());
create policy households_select on public.households for select to authenticated using(id in(select public.my_household_ids()));
create policy households_update on public.households for update to authenticated using(id=public.current_household_id()) with check(id=public.current_household_id());
create policy memberships_select on public.memberships for select to authenticated using(household_id in(select public.my_household_ids()));
create policy pairing_codes_select on public.pairing_codes for select to authenticated using(created_by=auth.uid());
create policy join_requests_select on public.join_requests for select to authenticated using(requester_id=auth.uid() or household_id=public.current_household_id());
create policy unlink_requests_select on public.unlink_requests for select to authenticated using(household_id in(select public.my_household_ids()));
create policy categories_select on public.categories for select to authenticated using(household_id is null or household_id in(select public.my_household_ids()));
create policy categories_insert on public.categories for insert to authenticated with check(household_id=public.current_household_id());
create policy categories_update on public.categories for update to authenticated using(household_id=public.current_household_id()) with check(household_id=public.current_household_id());
create policy goals_select on public.goals for select to authenticated using(household_id in(select public.my_household_ids()));
create policy goals_insert on public.goals for insert to authenticated with check(household_id=public.current_household_id() and created_by=auth.uid());
create policy goals_update on public.goals for update to authenticated using(household_id=public.current_household_id()) with check(household_id=public.current_household_id());
create policy templates_select on public.bill_templates for select to authenticated using(household_id in(select public.my_household_ids()));
create policy templates_insert on public.bill_templates for insert to authenticated with check(household_id=public.current_household_id() and created_by=auth.uid());
create policy templates_update on public.bill_templates for update to authenticated using(household_id=public.current_household_id()) with check(household_id=public.current_household_id());
create policy instances_select on public.bill_instances for select to authenticated using(household_id in(select public.my_household_ids()));
create policy instances_insert on public.bill_instances for insert to authenticated with check(household_id=public.current_household_id());
create policy instances_update on public.bill_instances for update to authenticated using(household_id=public.current_household_id()) with check(household_id=public.current_household_id());
create policy ledger_select on public.ledger_entries for select to authenticated using(household_id in(select public.my_household_ids()));
create policy ledger_insert on public.ledger_entries for insert to authenticated with check(author_id=auth.uid() and household_id=public.current_household_id());
create policy comments_select on public.entry_comments for select to authenticated using(household_id in(select public.my_household_ids()));
create policy comments_insert on public.entry_comments for insert to authenticated with check(author_id=auth.uid() and household_id=public.current_household_id() and exists(select 1 from public.ledger_entries e where e.id=entry_id and e.household_id=public.current_household_id()));
create policy budgets_select on public.budgets for select to authenticated using(household_id in(select public.my_household_ids()));
create policy budgets_insert on public.budgets for insert to authenticated with check(household_id=public.current_household_id());
create policy budgets_update on public.budgets for update to authenticated using(household_id=public.current_household_id()) with check(household_id=public.current_household_id());
create policy notifications_select on public.notifications for select to authenticated using(recipient_id=auth.uid());
create policy notifications_update on public.notifications for update to authenticated using(recipient_id=auth.uid()) with check(recipient_id=auth.uid());
create policy push_all on public.push_subscriptions for all to authenticated using(user_id=auth.uid()) with check(user_id=auth.uid());
create policy audit_select on public.audit_log for select to authenticated using(household_id in(select public.my_household_ids()));
revoke all on all tables in schema public from anon;
revoke all on all tables in schema public from authenticated;
-- RLS decides which household rows are visible. These grants only describe the
-- smallest SQL verbs the client needs; pairing and unlinking remain RPC-only.
grant select on public.profiles,public.households,public.memberships,public.categories,public.goals,public.bill_templates,public.bill_instances,public.ledger_entries,public.entry_comments,public.budgets,public.notifications,public.push_subscriptions,public.audit_log to authenticated;
grant update(display_name,avatar_key,locale,theme,digits,hide_amounts_in_push) on public.profiles to authenticated;
grant insert on public.categories to authenticated;
grant update(name_ar,name_en,icon,kind,sort_order,is_archived) on public.categories to authenticated;
grant insert on public.goals to authenticated;
grant update(name,icon,target_minor,deadline,archived) on public.goals to authenticated;
grant insert on public.bill_templates to authenticated;
grant update(name,icon,category_id,due_day,due_last_day,remind_days_before,estimated_amount_minor,default_payer_source,active,start_period) on public.bill_templates to authenticated;
grant insert on public.budgets to authenticated;
grant update(category_id,monthly_limit_minor) on public.budgets to authenticated;
grant insert on public.ledger_entries,public.entry_comments to authenticated;
grant insert,update on public.push_subscriptions to authenticated;
grant update(read_at) on public.notifications to authenticated;
grant select on public.v_household_balance,public.v_member_dues,public.v_active_entries to authenticated;
revoke update,delete on public.ledger_entries from authenticated;
revoke update on public.households from authenticated;grant update(name,large_amount_minor) on public.households to authenticated;
revoke update on public.bill_instances from authenticated;
revoke delete on public.bill_instances,public.ledger_entries,public.entry_comments from authenticated;
revoke update on public.notifications from authenticated;grant update(read_at) on public.notifications to authenticated;
revoke all on function public.create_household(text),public.regenerate_pairing_code(),public.preview_pairing_code(text),public.request_join(text),public.decide_join(uuid,boolean),public.cancel_pending_household(),public.request_unlink(),public.respond_unlink(text),public.report_month(date),public.ledger_checksum(date),public.server_time(),public.fnv1a_hash(text) from public,anon;
grant execute on function public.create_household(text),public.regenerate_pairing_code(),public.preview_pairing_code(text),public.request_join(text),public.decide_join(uuid,boolean),public.cancel_pending_household(),public.request_unlink(),public.respond_unlink(text),public.report_month(date),public.ledger_checksum(date),public.server_time(),public.fnv1a_hash(text) to authenticated;
revoke all on function public.generate_bill_instances(),public.generate_bill_reminders(),public.execute_due_unlinks(),public.purge_closed_households(),public.gen_pairing_code() from public,anon,authenticated;

alter publication supabase_realtime add table public.ledger_entries,public.bill_instances,public.bill_templates,public.notifications,public.entry_comments,public.budgets,public.goals,public.memberships,public.households,public.join_requests,public.unlink_requests,public.profiles;
insert into storage.buckets(id,name,public) values('receipts','receipts',false) on conflict(id) do nothing;
create policy receipts_read on storage.objects for select to authenticated using(bucket_id='receipts' and (storage.foldername(name))[1]=public.current_household_id()::text);
create policy receipts_insert on storage.objects for insert to authenticated with check(bucket_id='receipts' and (storage.foldername(name))[1]=public.current_household_id()::text);
create policy receipts_update on storage.objects for update to authenticated using(bucket_id='receipts' and (storage.foldername(name))[1]=public.current_household_id()::text) with check(bucket_id='receipts' and (storage.foldername(name))[1]=public.current_household_id()::text);
do $$ begin if exists(select 1 from pg_extension where extname='pg_cron') then perform cron.schedule('baytna_bills','7 * * * *',$c$select public.generate_bill_instances();select public.generate_bill_reminders();$c$);perform cron.schedule('baytna_unlinks','15 2 * * *',$c$select public.execute_due_unlinks();select public.purge_closed_households();$c$);end if;end $$;
insert into public.categories(household_id,key,name_ar,name_en,icon,kind,sort_order) values
(null,'electricity','كهربا','Electricity','electricity','expense',1),(null,'water','مية','Water','water','expense',2),(null,'gas','غاز','Gas','gas','expense',3),(null,'internet','نت','Internet','internet','expense',4),(null,'mobile','موبايل','Mobile','mobile','expense',5),(null,'rent','إيجار','Rent','rent','expense',6),(null,'food','أكل','Food','food','expense',7),(null,'groceries','خضار وفاكهة','Groceries','groceries','expense',8),(null,'transport','مواصلات','Transport','transport','expense',9),(null,'fuel','بنزين','Fuel','fuel','expense',10),(null,'health','علاج','Health','health','expense',11),(null,'education','مدارس ودروس','Education','education','expense',12),(null,'clothes','ملابس','Clothes','clothes','expense',13),(null,'gifts','هدايا','Gifts','gifts','expense',14),(null,'fun','ترفيه','Fun','fun','expense',15),(null,'maintenance','صيانة','Maintenance','maintenance','expense',16),(null,'kids','أطفال','Kids','kids','expense',17),(null,'installment','قسط وسُلفة','Installment','installment','expense',18),(null,'other','تاني','Other','other','expense',19),(null,'salary','مرتب','Salary','salary','income',20),(null,'bonus','مكافأة','Bonus','bonus','income',21),(null,'other_income','دخل تاني','Other income','other_income','income',22) on conflict do nothing;
-- ملاحظة: create policy instances_* أعلاه يعتمد على current_household_id؛ باقي القواعد يفرضها السيرفر.
