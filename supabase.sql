create table if not exists public.profiles (
 user_id uuid primary key references auth.users(id) on delete cascade,
 name text not null default '' check (char_length(name)<=80),
 currency text not null default 'USD' check (currency in ('USD','SYP','TRY','EUR','SAR','QAR','AED','JOD','EGP'))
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
