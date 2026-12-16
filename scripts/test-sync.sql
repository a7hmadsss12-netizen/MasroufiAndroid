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
