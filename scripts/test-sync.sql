\set ON_ERROR_STOP on
create role anon;
create role authenticated;
create schema auth;
create table auth.users(id uuid primary key);
create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
grant usage on schema auth to authenticated;
grant execute on function auth.uid() to authenticated;
\i supabase.sql
insert into auth.users values('11111111-1111-4111-8111-111111111111'),('22222222-2222-4222-8222-222222222222');
set role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',false);
insert into public.transactions(id,user_id,kind,category,amount,entry_date) values('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',auth.uid(),'expense','more',10,'2026-12-16');
select public.masroufi_apply_change('00000000-0000-4000-8000-000000000001','edit','{"id":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa","user_id":"11111111-1111-4111-8111-111111111111","before":{"amount":10},"after":{"amount":20}}');
select public.masroufi_apply_change('00000000-0000-4000-8000-000000000001','edit','{"id":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa","user_id":"11111111-1111-4111-8111-111111111111","before":{"amount":10},"after":{"amount":20}}');
do $$begin
 if (select amount from public.transactions where id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa')<>20 then raise exception 'edit failed';end if;
 if (select count(*) from public.masroufi_sync_ops)<>1 then raise exception 'duplicate operation';end if;
 begin
 perform public.masroufi_apply_change('00000000-0000-4000-8000-000000000002','edit','{"id":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa","user_id":"11111111-1111-4111-8111-111111111111","before":{"amount":10},"after":{"amount":30}}');
 raise exception 'conflict not detected';
 exception when serialization_failure then null;end;
end$$;
select public.masroufi_apply_change('00000000-0000-4000-8000-000000000003','profile','{"user_id":"11111111-1111-4111-8111-111111111111","before":{"finance_plan":{}},"after":{"finance_plan":{"debts":[{"id":"d1","name":"A","amount":20}],"wallets":[{"id":"main","name":"main"}]}}}');
select public.masroufi_apply_change('00000000-0000-4000-8000-000000000004','profile','{"user_id":"11111111-1111-4111-8111-111111111111","before":{"finance_plan":{}},"after":{"finance_plan":{"debts":[{"id":"d2","name":"B","amount":30}]}}}');
do $$begin
 if (select jsonb_array_length(finance_plan->'debts') from public.profiles where user_id=auth.uid())<>2 then raise exception 'plan merge failed';end if;
end$$;
select public.masroufi_apply_change('00000000-0000-4000-8000-000000000005','delete','{"id":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa","user_id":"11111111-1111-4111-8111-111111111111","before":{"amount":20},"after":{}}');
select public.masroufi_apply_change('00000000-0000-4000-8000-000000000005','delete','{"id":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa","user_id":"11111111-1111-4111-8111-111111111111","before":{"amount":20},"after":{}}');
do $$begin if exists(select 1 from public.transactions) then raise exception 'delete failed';end if;end$$;
select set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',false);
do $$begin if exists(select 1 from public.masroufi_sync_ops) or exists(select 1 from public.profiles) then raise exception 'RLS failed';end if;end$$;
reset role;
-- Exercise the standalone 1.5.1 upgrade on a profile with the previous constraint.
alter table public.profiles drop constraint profiles_currency_check;
alter table public.profiles add constraint profiles_currency_check
 check (currency in ('USD','SYP','TRY','EUR','SAR','QAR','AED','JOD','EGP'));
update public.profiles set currency='SYP' where user_id='11111111-1111-4111-8111-111111111111';
insert into public.transactions(id,user_id,kind,category,amount,entry_date) values
 ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','11111111-1111-4111-8111-111111111111','expense','more',12345,'2026-12-16');
\i migrations/1.5.1-syrian-pound.sql
\i migrations/1.5.1-syrian-pound.sql
do $$begin
 if (select currency from public.profiles where user_id='11111111-1111-4111-8111-111111111111') is distinct from 'SYP' then raise exception 'old currency changed';end if;
 if (select amount from public.transactions where id='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb') is distinct from 12345::numeric then raise exception 'existing amount changed';end if;
end$$;
set role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',false);
select public.masroufi_apply_change('00000000-0000-4000-8000-000000000006','profile','{"user_id":"11111111-1111-4111-8111-111111111111","before":{"currency":"SYP"},"after":{"currency":"SYP_NEW"}}');
do $$begin
 if (select currency from public.profiles where user_id=auth.uid()) is distinct from 'SYP_NEW' then raise exception 'new currency sync failed';end if;
 if (select amount from public.transactions where id='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb') is distinct from 12345::numeric then raise exception 'amount changed by currency setting';end if;
 begin
 update public.profiles set currency='UNKNOWN' where user_id=auth.uid();
 raise exception 'invalid currency accepted';
 exception when check_violation then null;end;
end$$;
reset role;

-- Simulate a pre-1.5.2 database and verify a non-destructive currency backfill.
drop trigger if exists masroufi_transaction_currency on public.transactions;
drop trigger if exists masroufi_transfer_currency on public.wallet_transfers;
alter table public.transactions drop column currency;
alter table public.wallet_transfers drop column currency;
update public.profiles set currency='SYP' where user_id='11111111-1111-4111-8111-111111111111';
insert into public.wallet_transfers(id,user_id,from_wallet,to_wallet,amount,entry_date) values
 ('cccccccc-cccc-4ccc-8ccc-cccccccccccc','11111111-1111-4111-8111-111111111111','main','other',77,'2026-12-16');
\i migrations/1.5.2-multicurrency.sql
\i migrations/1.5.2-multicurrency.sql
do $$begin
 if not exists(select 1 from public.transactions where id='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb' and currency='SYP' and amount=12345) then raise exception 'legacy transaction backfill failed';end if;
 if not exists(select 1 from public.wallet_transfers where id='cccccccc-cccc-4ccc-8ccc-cccccccccccc' and currency='SYP' and amount=77) then raise exception 'legacy transfer backfill failed';end if;
end$$;
set role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',false);
insert into public.transactions(id,user_id,kind,category,amount,entry_date,currency) values
 ('dddddddd-dddd-4ddd-8ddd-dddddddddddd',auth.uid(),'income','salary',100,'2026-12-16','USD'),
 ('eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee',auth.uid(),'expense','more',20,'2026-12-16','SYP_NEW');
insert into public.wallet_transfers(id,user_id,from_wallet,to_wallet,amount,entry_date,currency) values
 ('ffffffff-ffff-4fff-8fff-ffffffffffff',auth.uid(),'main','other',10,'2026-12-16','USD');
select public.masroufi_apply_change('00000000-0000-4000-8000-000000000007','edit','{"id":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee","user_id":"11111111-1111-4111-8111-111111111111","before":{"currency":"SYP_NEW","amount":20},"after":{"currency":"USD","amount":20}}');
do $$begin
 if not exists(select 1 from public.transactions where id='eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee' and currency='USD' and amount=20) then raise exception 'currency edit failed';end if;
 begin
  perform public.masroufi_apply_change('00000000-0000-4000-8000-000000000008','edit','{"id":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee","user_id":"11111111-1111-4111-8111-111111111111","before":{"currency":"SYP_NEW"},"after":{"currency":"SYP"}}');
  raise exception 'currency edit conflict not detected';
 exception when serialization_failure then null;end;
 begin
 insert into public.transactions(user_id,kind,category,amount,entry_date,currency) values(auth.uid(),'income','salary',100,'2026-12-16','INVALID');
 raise exception 'invalid transaction currency accepted';
 exception when check_violation then null;end;
end$$;
-- Mixed-currency restore keeps the original account setting.
select public.masroufi_apply_change('00000000-0000-4000-8000-000000000009','restore','{"settings":{"currency":"USD","name":"Test"},"plan":{"debts":[{"id":"d3","name":"C","amount":25,"currency":"SYP_NEW"}]},"multi_currency":true}');
do $$begin
 if (select currency from public.profiles where user_id=auth.uid()) is distinct from 'SYP' then raise exception 'restore changed account currency';end if;
 if not exists(select 1 from public.profiles p, jsonb_array_elements(p.finance_plan->'debts') d where p.user_id=auth.uid() and d->>'id'='d3' and d->>'currency'='SYP_NEW') then raise exception 'restore lost debt currency';end if;
end$$;
select set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',false);
do $$begin
 if exists(select 1 from public.transactions) or exists(select 1 from public.wallet_transfers) then raise exception 'multicurrency RLS failed';end if;
end$$;
reset role;

-- 1.6.0: applies twice without changing existing amounts or currency codes.
\i migrations/1.6.0-trash.sql
\i migrations/1.6.0-trash.sql
do $$begin
 if not exists(select 1 from public.transactions where id='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb' and currency='SYP' and amount=12345) then raise exception 'trash migration changed historical transaction';end if;
end$$;
set role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',false);
select public.masroufi_apply_change('00000000-0000-4000-8000-000000000010','trash_transaction','{"id":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee","user_id":"11111111-1111-4111-8111-111111111111","before":{"amount":20,"currency":"USD"}}');
select public.masroufi_apply_change('00000000-0000-4000-8000-000000000010','trash_transaction','{"id":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee","user_id":"11111111-1111-4111-8111-111111111111"}');
do $$begin
 if exists(select 1 from public.transactions where id='eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee') then raise exception 'trash kept live transaction';end if;
 if (select count(*) from public.masroufi_trash where transaction_id='eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee' and payload->>'currency'='USD' and (payload->>'amount')::numeric=20)<>1 then raise exception 'trash snapshot or idempotency failed';end if;
end$$;
select set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',false);
do $$begin
 if exists(select 1 from public.masroufi_trash) then raise exception 'trash RLS failed';end if;
 begin
 perform public.masroufi_apply_change('00000000-0000-4000-8000-000000000011','restore_transaction','{"id":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee","user_id":"22222222-2222-4222-8222-222222222222","delete_op":"00000000-0000-4000-8000-000000000010"}');
 raise exception 'cross-account restore allowed';
 exception when serialization_failure then null;end;
end$$;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',false);
select public.masroufi_apply_change('00000000-0000-4000-8000-000000000012','restore_transaction','{"id":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee","user_id":"11111111-1111-4111-8111-111111111111","delete_op":"00000000-0000-4000-8000-000000000010"}');
select public.masroufi_apply_change('00000000-0000-4000-8000-000000000012','restore_transaction','{"id":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee","user_id":"11111111-1111-4111-8111-111111111111","delete_op":"00000000-0000-4000-8000-000000000010"}');
do $$begin
 if not exists(select 1 from public.transactions where id='eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee' and amount=20 and currency='USD') then raise exception 'restore lost data';end if;
 if exists(select 1 from public.masroufi_trash where transaction_id='eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee') then raise exception 'restore kept trash copy';end if;
end$$;
-- Older clients still use the old delete name; retain historical SYP.
select public.masroufi_apply_change('00000000-0000-4000-8000-000000000013','delete','{"id":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb","user_id":"11111111-1111-4111-8111-111111111111","before":{"amount":12345,"currency":"SYP"}}');
reset role;
update public.masroufi_trash set deleted_at=now()-interval '31 days' where transaction_id='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
set role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',false);
do $$begin
 if exists(select 1 from public.masroufi_trash where transaction_id='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb') then raise exception 'expired copy visible';end if;
 begin
 perform public.masroufi_apply_change('00000000-0000-4000-8000-000000000014','restore_transaction','{"id":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb","user_id":"11111111-1111-4111-8111-111111111111","delete_op":"00000000-0000-4000-8000-000000000013"}');
 raise exception 'expired restore allowed';
 exception when serialization_failure then null;end;
end$$;
reset role;
