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
