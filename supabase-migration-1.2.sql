-- 1.2 additive migration; run after 1.1 migration. Existing entries remain in main wallet.
alter table public.profiles add column if not exists finance_plan jsonb not null default '{}'::jsonb;
alter table public.transactions add column if not exists wallet_id text not null default 'main' check (char_length(wallet_id)<=80);
alter table public.transactions add column if not exists recurring_id text not null default '' check (char_length(recurring_id)<=80);
alter table public.transactions add column if not exists receipt text not null default '' check (char_length(receipt)<=480000);
create unique index if not exists recurring_month_unique on public.transactions(user_id,recurring_id,(extract(year from entry_date)),(extract(month from entry_date))) where recurring_id<>'';
