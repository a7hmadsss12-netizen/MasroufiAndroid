create table if not exists public.profiles (
 user_id uuid primary key references auth.users(id) on delete cascade,
 name text not null default '' check (char_length(name)<=80),
 currency text not null default 'USD' check (currency in ('USD','SYP','SYP_NEW','TRY','EUR','SAR','QAR','AED','JOD','EGP'))
);
create table if not exists public.transactions (
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references auth.users(id) on delete cascade,
 kind text not null check (kind in ('income','expense','charity')),
 category text not null,
 amount numeric(15,2) not null check (amount>0),
 entry_date date not null,
 note text not null default '' check (char_length(note)<=400),
 created_at timestamptz not null default now(),
 check ((kind='income' and category in ('salary','wallet','opening','more')) or (kind='expense' and category in ('food','transport','bill','shop','health','book','family','coffee','more')) or (kind='charity' and category in ('heart','family','more')))
);
create index if not exists transactions_user_date_idx on public.transactions(user_id,entry_date desc,created_at desc);
alter table public.profiles enable row level security;
alter table public.transactions enable row level security;
revoke all on public.profiles, public.transactions from anon;
grant select, insert, update, delete on public.profiles, public.transactions to authenticated;
drop policy if exists own_profile on public.profiles;
create policy own_profile on public.profiles for all to authenticated using ((select auth.uid())=user_id) with check ((select auth.uid())=user_id);
drop policy if exists own_transactions on public.transactions;
create policy own_transactions on public.transactions for all to authenticated using ((select auth.uid())=user_id) with check ((select auth.uid())=user_id);

-- 1.1.0: additive migration, preserves existing transactions.
alter table public.transactions add column if not exists custom_name text not null default '' check (char_length(custom_name)<=80);
alter table public.transactions add column if not exists icon text not null default '' check (char_length(icon)<=32);

-- 1.2 additive migration; run after 1.1 migration. Existing entries remain in main wallet.
alter table public.profiles add column if not exists finance_plan jsonb not null default '{}'::jsonb;
alter table public.transactions add column if not exists wallet_id text not null default 'main' check (char_length(wallet_id)<=80);
alter table public.transactions add column if not exists recurring_id text not null default '' check (char_length(recurring_id)<=80);
alter table public.transactions add column if not exists receipt text not null default '' check (char_length(receipt)<=480000);
create unique index if not exists recurring_month_unique on public.transactions(user_id,recurring_id,(extract(year from entry_date)),(extract(month from entry_date))) where recurring_id<>'';

-- Masroufi 1.4: atomic wallet transfers; existing tables unchanged.
create table if not exists public.wallet_transfers (
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references auth.users(id) on delete cascade,
 from_wallet text not null check (char_length(from_wallet) between 1 and 80),
 to_wallet text not null check (char_length(to_wallet) between 1 and 80),
 amount numeric(15,2) not null check (amount>0),
 entry_date date not null,
 note text not null default '' check (char_length(note)<=400),
 created_at timestamptz not null default now(),
 check (from_wallet<>to_wallet)
);
alter table public.wallet_transfers enable row level security;
revoke all on public.wallet_transfers from anon, authenticated;
grant select, insert on public.wallet_transfers to authenticated;
drop policy if exists own_transfer_read on public.wallet_transfers;
create policy own_transfer_read on public.wallet_transfers for select to authenticated using ((select auth.uid())=user_id);
drop policy if exists own_transfer_insert on public.wallet_transfers;
create policy own_transfer_insert on public.wallet_transfers for insert to authenticated with check ((select auth.uid())=user_id);
create index if not exists wallet_transfers_user_date_idx on public.wallet_transfers(user_id,entry_date desc);
notify pgrst, 'reload schema';

-- Masroufi 1.5.0: idempotent offline edits, deletes, profile updates and recovery.
-- Apply after migrations/1.4-wallet-transfers.sql.
create table if not exists public.masroufi_sync_ops (
 user_id uuid not null references auth.users(id) on delete cascade,
 op_id uuid not null,
 result jsonb not null,
 created_at timestamptz not null default now(),
 primary key(user_id,op_id)
);
alter table public.masroufi_sync_ops enable row level security;
revoke all on public.masroufi_sync_ops from anon, authenticated;
grant select,insert on public.masroufi_sync_ops to authenticated;
drop policy if exists own_sync_read on public.masroufi_sync_ops;
create policy own_sync_read on public.masroufi_sync_ops for select to authenticated using ((select auth.uid())=user_id);
drop policy if exists own_sync_insert on public.masroufi_sync_ops;
create policy own_sync_insert on public.masroufi_sync_ops for insert to authenticated with check ((select auth.uid())=user_id);

-- Merge changes to distinct plan entries; refuse a conflict on the same entry.
create or replace function public.masroufi_merge_plan(p_current jsonb,p_before jsonb,p_after jsonb)
returns jsonb language plpgsql immutable security invoker set search_path='' as $$
declare cur jsonb:=coalesce(p_current,'{}'); bef jsonb:=coalesce(p_before,'{}'); aft jsonb:=coalesce(p_after,'{}');
 field text; ident text; old_item jsonb; new_item jsonb; current_item jsonb; arr jsonb;
begin
 foreach field in array array['wallets','debts','goals','recurring','favorites'] loop
  if coalesce(bef->field,'[]'::jsonb)=coalesce(aft->field,'[]'::jsonb) then continue; end if;
  if field='favorites' then
   if coalesce(cur->field,'[]'::jsonb)<>coalesce(bef->field,'[]'::jsonb) and coalesce(cur->field,'[]'::jsonb)<>coalesce(aft->field,'[]'::jsonb) then raise exception 'plan conflict' using errcode='40001';end if;
   cur:=jsonb_set(cur,array[field],coalesce(aft->field,'[]'::jsonb),true);continue;
  end if;
  arr:=coalesce(cur->field,'[]'::jsonb);
  for ident in select distinct x->>'id' from jsonb_array_elements(coalesce(bef->field,'[]'::jsonb)||coalesce(aft->field,'[]'::jsonb)) x where x->>'id' is not null loop
   select x into old_item from jsonb_array_elements(coalesce(bef->field,'[]'::jsonb)) x where x->>'id'=ident limit 1;
   select x into new_item from jsonb_array_elements(coalesce(aft->field,'[]'::jsonb)) x where x->>'id'=ident limit 1;
   if old_item is not distinct from new_item then continue;end if;
   select x into current_item from jsonb_array_elements(arr) x where x->>'id'=ident limit 1;
   if current_item is distinct from old_item and current_item is distinct from new_item then raise exception 'plan conflict' using errcode='40001';end if;
   select coalesce(jsonb_agg(x),'[]'::jsonb) into arr from jsonb_array_elements(arr) x where x->>'id' is distinct from ident;
   if new_item is not null then arr:=arr||jsonb_build_array(new_item);end if;
  end loop;
  cur:=jsonb_set(cur,array[field],arr,true);
 end loop;
 field:='budgets';
 for ident in select distinct x from jsonb_object_keys(coalesce(bef->field,'{}'::jsonb)||coalesce(aft->field,'{}'::jsonb)) x loop
  old_item:=bef->field->ident;new_item:=aft->field->ident;current_item:=cur->field->ident;
  if old_item is not distinct from new_item then continue;end if;
  if current_item is distinct from old_item and current_item is distinct from new_item then raise exception 'budget conflict' using errcode='40001';end if;
  arr:=coalesce(cur->field,'{}'::jsonb);
  if new_item is null then arr:=arr-ident;else arr:=jsonb_set(arr,array[ident],new_item,true);end if;
  cur:=jsonb_set(cur,array[field],arr,true);
 end loop;
 return cur;
end $$;
revoke all on function public.masroufi_merge_plan(jsonb,jsonb,jsonb) from public,anon;
grant execute on function public.masroufi_merge_plan(jsonb,jsonb,jsonb) to authenticated;

create or replace function public.masroufi_apply_change(p_op uuid,p_kind text,p_data jsonb)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare uid uuid:=auth.uid(); output jsonb; current_row jsonb; before_row jsonb; after_row jsonb;
 tx public.transactions%rowtype; profile public.profiles%rowtype; ident uuid; field text; val jsonb;
 merged jsonb; restore_plan jsonb; entry jsonb; arr jsonb;
begin
 if uid is null or p_op is null then raise exception 'not authenticated' using errcode='42501';end if;
 perform pg_advisory_xact_lock(hashtextextended(uid::text,0));
 select result into output from public.masroufi_sync_ops where user_id=uid and op_id=p_op;
 if found then
  if output->>'kind' is distinct from p_kind then raise exception 'operation identifier reused' using errcode='22023';end if;
  if p_kind='delete' then return jsonb_build_object('id',output->>'id','deleted',true);
  elsif p_kind='edit' then
   select * into tx from public.transactions where id=(output->>'id')::uuid and user_id=uid;
   if not found then raise exception 'transaction missing' using errcode='40001';end if;
   return to_jsonb(tx);
  else
   select * into profile from public.profiles where user_id=uid;
   if not found then raise exception 'profile missing' using errcode='40001';end if;
   return to_jsonb(profile);
  end if;
 end if;
 if p_kind in ('edit','delete') then
  if p_data->>'user_id' is distinct from uid::text then raise exception 'wrong account' using errcode='42501';end if;
  ident:=(p_data->>'id')::uuid;before_row:=coalesce(p_data->'before','{}');after_row:=coalesce(p_data->'after','{}');
  select * into tx from public.transactions where id=ident and user_id=uid for update;
  if not found then
   if p_kind='delete' then output:=jsonb_build_object('id',ident,'deleted',true);
   else raise exception 'transaction missing' using errcode='40001';end if;
  else
   current_row:=to_jsonb(tx);
   for field,val in select key,value from jsonb_each(before_row) loop
    if current_row->field is distinct from val and (p_kind='delete' or current_row->field is distinct from after_row->field) then raise exception 'transaction conflict' using errcode='40001';end if;
   end loop;
   if p_kind='delete' then
    delete from public.transactions where id=ident and user_id=uid;output:=jsonb_build_object('id',ident,'deleted',true);
   else
    tx:=jsonb_populate_record(tx,after_row);
    update public.transactions set kind=tx.kind,category=tx.category,amount=tx.amount,entry_date=tx.entry_date,note=tx.note,custom_name=tx.custom_name,icon=tx.icon,wallet_id=tx.wallet_id,recurring_id=tx.recurring_id,receipt=tx.receipt where id=ident and user_id=uid returning * into tx;
    output:=to_jsonb(tx);
   end if;
  end if;
 elsif p_kind in ('profile','restore') then
  if p_kind='profile' and p_data->>'user_id' is distinct from uid::text then raise exception 'wrong account' using errcode='42501';end if;
  select * into profile from public.profiles where user_id=uid for update;
  if not found then
   insert into public.profiles(user_id,name,currency,finance_plan) values(uid,coalesce(p_data->'before'->>'name',p_data->'settings'->>'name',''),coalesce(p_data->'before'->>'currency',p_data->'settings'->>'currency','USD'),coalesce(p_data->'before'->'finance_plan','{}')) returning * into profile;
  end if;
  if p_kind='profile' then
   before_row:=coalesce(p_data->'before','{}');after_row:=coalesce(p_data->'after','{}');current_row:=to_jsonb(profile);
   foreach field in array array['name','currency'] loop
    if after_row ? field and current_row->field is distinct from before_row->field and current_row->field is distinct from after_row->field then raise exception 'profile conflict' using errcode='40001';end if;
   end loop;
   if after_row ? 'name' then profile.name:=after_row->>'name';end if;
   if after_row ? 'currency' then profile.currency:=after_row->>'currency';end if;
   if after_row ? 'finance_plan' then profile.finance_plan:=public.masroufi_merge_plan(profile.finance_plan,before_row->'finance_plan',after_row->'finance_plan');end if;
  else
   if profile.currency is distinct from p_data->'settings'->>'currency' then raise exception 'currency conflict' using errcode='40001';end if;
   merged:=coalesce(profile.finance_plan,'{}');restore_plan:=coalesce(p_data->'plan','{}');
   foreach field in array array['wallets','debts','goals','recurring'] loop
    arr:=coalesce(merged->field,'[]'::jsonb);
    for entry in select x from jsonb_array_elements(coalesce(restore_plan->field,'[]'::jsonb)) x loop
     if not exists(select 1 from jsonb_array_elements(arr) x where x->>'id'=entry->>'id') then arr:=arr||jsonb_build_array(entry);end if;
    end loop;
    merged:=jsonb_set(merged,array[field],arr,true);
   end loop;
   merged:=jsonb_set(merged,array['budgets'],coalesce(restore_plan->'budgets','{}'::jsonb)||coalesce(merged->'budgets','{}'::jsonb),true);
   profile.finance_plan:=merged;
   if profile.name='' then profile.name:=coalesce(p_data->'settings'->>'name','');end if;
  end if;
  update public.profiles set name=profile.name,currency=profile.currency,finance_plan=profile.finance_plan where user_id=uid returning * into profile;
  output:=to_jsonb(profile);
 else raise exception 'unknown operation' using errcode='22023';end if;
 insert into public.masroufi_sync_ops(user_id,op_id,result) values(uid,p_op,jsonb_build_object('kind',p_kind,'id',case when p_kind in ('edit','delete') then p_data->>'id' else uid::text end));
 return output;
end $$;
revoke all on function public.masroufi_apply_change(uuid,text,jsonb) from public,anon;
grant execute on function public.masroufi_apply_change(uuid,text,jsonb) to authenticated;
notify pgrst, 'reload schema';

-- Masroufi 1.5.1: add a separate internal identifier for the new Syrian pound.
-- No balances, existing currency codes, or transaction amounts are modified.
begin;
alter table public.profiles drop constraint if exists profiles_currency_check;
alter table public.profiles add constraint profiles_currency_check
  check (currency in ('USD','SYP','SYP_NEW','TRY','EUR','SAR','QAR','AED','JOD','EGP'));
notify pgrst, 'reload schema';
commit;

-- Masroufi 1.5.2: independent currency for every transaction and same-currency transfer.
-- Run on a 1.5.0 or newer database, after syncing old versions. No amounts are converted.
begin;
alter table public.profiles drop constraint if exists profiles_currency_check;
alter table public.profiles add constraint profiles_currency_check
 check (currency in ('USD','SYP','SYP_NEW','TRY','EUR','SAR','QAR','AED','JOD','EGP'));
alter table public.transactions add column if not exists currency text;
alter table public.wallet_transfers add column if not exists currency text;
-- Use the original account display currency only for pre-existing untagged rows.
update public.transactions t set currency=coalesce((select p.currency from public.profiles p where p.user_id=t.user_id),'USD') where t.currency is null;
update public.wallet_transfers t set currency=coalesce((select p.currency from public.profiles p where p.user_id=t.user_id),'USD') where t.currency is null;
alter table public.transactions alter column currency set not null;
alter table public.wallet_transfers alter column currency set not null;
alter table public.transactions drop constraint if exists transactions_currency_check;
alter table public.transactions add constraint transactions_currency_check
 check (currency in ('USD','SYP','SYP_NEW','TRY','EUR','SAR','QAR','AED','JOD','EGP'));
alter table public.wallet_transfers drop constraint if exists wallet_transfers_currency_check;
alter table public.wallet_transfers add constraint wallet_transfers_currency_check
 check (currency in ('USD','SYP','SYP_NEW','TRY','EUR','SAR','QAR','AED','JOD','EGP'));
-- Legacy pending additions from 1.5.0 may omit currency. Keep their account denomination.
create or replace function public.masroufi_set_legacy_currency()
returns trigger language plpgsql security invoker set search_path='' as $$
begin
 if new.currency is null then
  new.currency:=coalesce((select p.currency from public.profiles p where p.user_id=new.user_id),'USD');
 end if;
 return new;
end $$;
drop trigger if exists masroufi_transaction_currency on public.transactions;
create trigger masroufi_transaction_currency before insert on public.transactions for each row execute function public.masroufi_set_legacy_currency();
drop trigger if exists masroufi_transfer_currency on public.wallet_transfers;
create trigger masroufi_transfer_currency before insert on public.wallet_transfers for each row execute function public.masroufi_set_legacy_currency();

-- Offline currency edits/deletes use the same conflict detection and operation IDs.
create or replace function public.masroufi_apply_change(p_op uuid,p_kind text,p_data jsonb)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare uid uuid:=auth.uid(); output jsonb; current_row jsonb; before_row jsonb; after_row jsonb;
 tx public.transactions%rowtype; profile public.profiles%rowtype; ident uuid; field text; val jsonb;
 merged jsonb; restore_plan jsonb; entry jsonb; arr jsonb;
begin
 if uid is null or p_op is null then raise exception 'not authenticated' using errcode='42501';end if;
 perform pg_advisory_xact_lock(hashtextextended(uid::text,0));
 select result into output from public.masroufi_sync_ops where user_id=uid and op_id=p_op;
 if found then
  if output->>'kind' is distinct from p_kind then raise exception 'operation identifier reused' using errcode='22023';end if;
  if p_kind='delete' then return jsonb_build_object('id',output->>'id','deleted',true);
  elsif p_kind='edit' then
   select * into tx from public.transactions where id=(output->>'id')::uuid and user_id=uid;
   if not found then raise exception 'transaction missing' using errcode='40001';end if;
   return to_jsonb(tx);
  else
   select * into profile from public.profiles where user_id=uid;
   if not found then raise exception 'profile missing' using errcode='40001';end if;
   return to_jsonb(profile);
  end if;
 end if;
 if p_kind in ('edit','delete') then
  if p_data->>'user_id' is distinct from uid::text then raise exception 'wrong account' using errcode='42501';end if;
  ident:=(p_data->>'id')::uuid;before_row:=coalesce(p_data->'before','{}');after_row:=coalesce(p_data->'after','{}');
  select * into tx from public.transactions where id=ident and user_id=uid for update;
  if not found then
   if p_kind='delete' then output:=jsonb_build_object('id',ident,'deleted',true);
   else raise exception 'transaction missing' using errcode='40001';end if;
  else
   current_row:=to_jsonb(tx);
   for field,val in select key,value from jsonb_each(before_row) loop
    if current_row->field is distinct from val and (p_kind='delete' or current_row->field is distinct from after_row->field) then raise exception 'transaction conflict' using errcode='40001';end if;
   end loop;
   if p_kind='delete' then
    delete from public.transactions where id=ident and user_id=uid;output:=jsonb_build_object('id',ident,'deleted',true);
   else
    tx:=jsonb_populate_record(tx,after_row);
    update public.transactions set kind=tx.kind,category=tx.category,amount=tx.amount,entry_date=tx.entry_date,note=tx.note,custom_name=tx.custom_name,icon=tx.icon,wallet_id=tx.wallet_id,recurring_id=tx.recurring_id,receipt=tx.receipt,currency=tx.currency where id=ident and user_id=uid returning * into tx;
    output:=to_jsonb(tx);
   end if;
  end if;
 elsif p_kind in ('profile','restore') then
  if p_kind='profile' and p_data->>'user_id' is distinct from uid::text then raise exception 'wrong account' using errcode='42501';end if;
  select * into profile from public.profiles where user_id=uid for update;
  if not found then
   insert into public.profiles(user_id,name,currency,finance_plan) values(uid,coalesce(p_data->'before'->>'name',p_data->'settings'->>'name',''),coalesce(p_data->'before'->>'currency',p_data->'settings'->>'currency','USD'),coalesce(p_data->'before'->'finance_plan','{}')) returning * into profile;
  end if;
  if p_kind='profile' then
   before_row:=coalesce(p_data->'before','{}');after_row:=coalesce(p_data->'after','{}');current_row:=to_jsonb(profile);
   foreach field in array array['name','currency'] loop
    if after_row ? field and current_row->field is distinct from before_row->field and current_row->field is distinct from after_row->field then raise exception 'profile conflict' using errcode='40001';end if;
   end loop;
   if after_row ? 'name' then profile.name:=after_row->>'name';end if;
   if after_row ? 'currency' then profile.currency:=after_row->>'currency';end if;
   if after_row ? 'finance_plan' then profile.finance_plan:=public.masroufi_merge_plan(profile.finance_plan,before_row->'finance_plan',after_row->'finance_plan');end if;
  else
   if coalesce(p_data->>'multi_currency','false')<>'true' and profile.currency is distinct from p_data->'settings'->>'currency' then raise exception 'currency conflict' using errcode='40001';end if;
   merged:=coalesce(profile.finance_plan,'{}');restore_plan:=coalesce(p_data->'plan','{}');
   foreach field in array array['wallets','debts','goals','recurring'] loop
    arr:=coalesce(merged->field,'[]'::jsonb);
    for entry in select x from jsonb_array_elements(coalesce(restore_plan->field,'[]'::jsonb)) x loop
     if not exists(select 1 from jsonb_array_elements(arr) x where x->>'id'=entry->>'id') then arr:=arr||jsonb_build_array(entry);end if;
    end loop;
    merged:=jsonb_set(merged,array[field],arr,true);
   end loop;
   merged:=jsonb_set(merged,array['budgets'],coalesce(restore_plan->'budgets','{}'::jsonb)||coalesce(merged->'budgets','{}'::jsonb),true);
   profile.finance_plan:=merged;
   if profile.name='' then profile.name:=coalesce(p_data->'settings'->>'name','');end if;
  end if;
  update public.profiles set name=profile.name,currency=profile.currency,finance_plan=profile.finance_plan where user_id=uid returning * into profile;
  output:=to_jsonb(profile);
 else raise exception 'unknown operation' using errcode='22023';end if;
 insert into public.masroufi_sync_ops(user_id,op_id,result) values(uid,p_op,jsonb_build_object('kind',p_kind,'id',case when p_kind in ('edit','delete') then p_data->>'id' else uid::text end));
 return output;
end $$;
revoke all on function public.masroufi_apply_change(uuid,text,jsonb) from public,anon;
grant execute on function public.masroufi_apply_change(uuid,text,jsonb) to authenticated;
notify pgrst, 'reload schema';
commit;

-- Masroufi 1.6.0: recover deleted transactions for 30 days. Requires 1.5.2.
-- No existing transactions, balances, currency codes, or amounts are modified by this migration.
begin;
create table if not exists public.masroufi_trash (
 user_id uuid not null references auth.users(id) on delete cascade,
 transaction_id uuid not null,
 delete_op uuid not null,
 deleted_at timestamptz not null default now(),
 payload jsonb not null,
 primary key(user_id,transaction_id),
 unique(user_id,delete_op),
 check (payload->>'user_id'=user_id::text and payload->>'id'=transaction_id::text)
);
alter table public.masroufi_trash enable row level security;
revoke all on public.masroufi_trash from public,anon,authenticated;
grant select,insert,delete on public.masroufi_trash to authenticated;
drop policy if exists own_trash_read on public.masroufi_trash;
create policy own_trash_read on public.masroufi_trash for select to authenticated using ((select auth.uid())=user_id and deleted_at>now()-interval '30 days');
drop policy if exists own_trash_insert on public.masroufi_trash;
create policy own_trash_insert on public.masroufi_trash for insert to authenticated with check ((select auth.uid())=user_id and deleted_at<=now() and deleted_at>now()-interval '1 minute');
drop policy if exists own_trash_delete on public.masroufi_trash;
create policy own_trash_delete on public.masroufi_trash for delete to authenticated using ((select auth.uid())=user_id);
-- Expired copies are invisible to clients. Clean them with a narrow definer function
-- in the same transaction before changes, avoiding an expired primary-key conflict.
create or replace function public.masroufi_purge_expired_trash()
returns void language sql security definer set search_path='' as $$
 delete from public.masroufi_trash where user_id=auth.uid() and deleted_at<=now()-interval '30 days';
$$;
revoke all on function public.masroufi_purge_expired_trash() from public,anon;
grant execute on function public.masroufi_purge_expired_trash() to authenticated;
create or replace function public.masroufi_apply_change(p_op uuid,p_kind text,p_data jsonb)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare uid uuid:=auth.uid(); output jsonb; current_row jsonb; before_row jsonb; after_row jsonb;
 tx public.transactions%rowtype; profile public.profiles%rowtype; ident uuid; field text; val jsonb;
 merged jsonb; restore_plan jsonb; entry jsonb; arr jsonb; deleted_row public.masroufi_trash%rowtype;
begin
 if uid is null or p_op is null then raise exception 'not authenticated' using errcode='42501';end if;
 perform pg_advisory_xact_lock(hashtextextended(uid::text,0));
 perform public.masroufi_purge_expired_trash();
 select result into output from public.masroufi_sync_ops where user_id=uid and op_id=p_op;
 if found then
  if output->>'kind' is distinct from p_kind then raise exception 'operation identifier reused' using errcode='22023';end if;
  if p_kind in ('delete','trash_transaction') then
   select * into deleted_row from public.masroufi_trash where user_id=uid and transaction_id=(output->>'id')::uuid and deleted_at>now()-interval '30 days';
   return jsonb_build_object('id',output->>'id','deleted',true,'trash',case when found then to_jsonb(deleted_row) else null end);
  elsif p_kind in ('edit','restore_transaction') then
   select * into tx from public.transactions where id=(output->>'id')::uuid and user_id=uid;
   if not found then raise exception 'transaction missing' using errcode='40001';end if;
   return to_jsonb(tx);
  else
   select * into profile from public.profiles where user_id=uid;
   if not found then raise exception 'profile missing' using errcode='40001';end if;
   return to_jsonb(profile);
  end if;
 end if;
 if p_kind in ('edit','delete','trash_transaction') then
  if p_data->>'user_id' is distinct from uid::text then raise exception 'wrong account' using errcode='42501';end if;
  ident:=(p_data->>'id')::uuid;before_row:=coalesce(p_data->'before','{}');after_row:=coalesce(p_data->'after','{}');
  select * into tx from public.transactions where id=ident and user_id=uid for update;
  if not found then
   if p_kind='trash_transaction' then
    select * into deleted_row from public.masroufi_trash where user_id=uid and transaction_id=ident and deleted_at>now()-interval '30 days';
    if not found then raise exception 'transaction missing' using errcode='40001';end if;
    output:=jsonb_build_object('id',ident,'deleted',true,'trash',to_jsonb(deleted_row));
   elsif p_kind='delete' then output:=jsonb_build_object('id',ident,'deleted',true);
   else raise exception 'transaction missing' using errcode='40001';end if;
  else
   current_row:=to_jsonb(tx);
   for field,val in select key,value from jsonb_each(before_row) loop
    if current_row->field is distinct from val and (p_kind in ('delete','trash_transaction') or current_row->field is distinct from after_row->field) then raise exception 'transaction conflict' using errcode='40001';end if;
   end loop;
   if p_kind in ('delete','trash_transaction') then
    delete from public.masroufi_trash where user_id=uid and transaction_id=ident;
    insert into public.masroufi_trash(user_id,transaction_id,delete_op,payload) values(uid,ident,p_op,to_jsonb(tx)) returning * into deleted_row;
    delete from public.transactions where id=ident and user_id=uid;
    output:=jsonb_build_object('id',ident,'deleted',true,'trash',to_jsonb(deleted_row));
   else
    tx:=jsonb_populate_record(tx,after_row);
    update public.transactions set kind=tx.kind,category=tx.category,amount=tx.amount,entry_date=tx.entry_date,note=tx.note,custom_name=tx.custom_name,icon=tx.icon,wallet_id=tx.wallet_id,recurring_id=tx.recurring_id,receipt=tx.receipt,currency=tx.currency where id=ident and user_id=uid returning * into tx;
    output:=to_jsonb(tx);
   end if;
  end if;
 elsif p_kind='restore_transaction' then
  if p_data->>'user_id' is distinct from uid::text then raise exception 'wrong account' using errcode='42501';end if;
  ident:=(p_data->>'id')::uuid;
  select * into deleted_row from public.masroufi_trash where user_id=uid and transaction_id=ident and delete_op=(p_data->>'delete_op')::uuid and deleted_at>now()-interval '30 days';
  if not found then raise exception 'trash expired or missing' using errcode='40001';end if;
  if exists(select 1 from public.transactions where id=ident) then raise exception 'transaction already exists' using errcode='40001';end if;
  tx:=jsonb_populate_record(null::public.transactions,deleted_row.payload);
  if tx.user_id is distinct from uid or tx.id is distinct from ident then raise exception 'invalid trash ownership' using errcode='42501';end if;
  insert into public.transactions select (tx).* returning * into tx;
  delete from public.masroufi_trash where user_id=uid and transaction_id=ident and delete_op=deleted_row.delete_op;
  output:=to_jsonb(tx);
 elsif p_kind in ('profile','restore') then
  if p_kind='profile' and p_data->>'user_id' is distinct from uid::text then raise exception 'wrong account' using errcode='42501';end if;
  select * into profile from public.profiles where user_id=uid for update;
  if not found then
   insert into public.profiles(user_id,name,currency,finance_plan) values(uid,coalesce(p_data->'before'->>'name',p_data->'settings'->>'name',''),coalesce(p_data->'before'->>'currency',p_data->'settings'->>'currency','USD'),coalesce(p_data->'before'->'finance_plan','{}')) returning * into profile;
  end if;
  if p_kind='profile' then
   before_row:=coalesce(p_data->'before','{}');after_row:=coalesce(p_data->'after','{}');current_row:=to_jsonb(profile);
   foreach field in array array['name','currency'] loop
    if after_row ? field and current_row->field is distinct from before_row->field and current_row->field is distinct from after_row->field then raise exception 'profile conflict' using errcode='40001';end if;
   end loop;
   if after_row ? 'name' then profile.name:=after_row->>'name';end if;
   if after_row ? 'currency' then profile.currency:=after_row->>'currency';end if;
   if after_row ? 'finance_plan' then profile.finance_plan:=public.masroufi_merge_plan(profile.finance_plan,before_row->'finance_plan',after_row->'finance_plan');end if;
  else
   if coalesce(p_data->>'multi_currency','false')<>'true' and profile.currency is distinct from p_data->'settings'->>'currency' then raise exception 'currency conflict' using errcode='40001';end if;
   merged:=coalesce(profile.finance_plan,'{}');restore_plan:=coalesce(p_data->'plan','{}');
   foreach field in array array['wallets','debts','goals','recurring'] loop
    arr:=coalesce(merged->field,'[]'::jsonb);
    for entry in select x from jsonb_array_elements(coalesce(restore_plan->field,'[]'::jsonb)) x loop
     if not exists(select 1 from jsonb_array_elements(arr) x where x->>'id'=entry->>'id') then arr:=arr||jsonb_build_array(entry);end if;
    end loop;
    merged:=jsonb_set(merged,array[field],arr,true);
   end loop;
   merged:=jsonb_set(merged,array['budgets'],coalesce(restore_plan->'budgets','{}'::jsonb)||coalesce(merged->'budgets','{}'::jsonb),true);
   profile.finance_plan:=merged;
   if profile.name='' then profile.name:=coalesce(p_data->'settings'->>'name','');end if;
  end if;
  update public.profiles set name=profile.name,currency=profile.currency,finance_plan=profile.finance_plan where user_id=uid returning * into profile;
  output:=to_jsonb(profile);
 else raise exception 'unknown operation' using errcode='22023';end if;
 insert into public.masroufi_sync_ops(user_id,op_id,result) values(uid,p_op,jsonb_build_object('kind',p_kind,'id',case when p_kind in ('edit','delete','trash_transaction','restore_transaction') then p_data->>'id' else uid::text end));
 return output;
end $$;
revoke all on function public.masroufi_apply_change(uuid,text,jsonb) from public,anon;
grant execute on function public.masroufi_apply_change(uuid,text,jsonb) to authenticated;
notify pgrst, 'reload schema';
commit;
