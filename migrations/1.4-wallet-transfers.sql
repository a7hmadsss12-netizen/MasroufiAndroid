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
