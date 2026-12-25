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
