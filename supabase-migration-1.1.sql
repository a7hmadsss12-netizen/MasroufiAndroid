-- 1.1.0: additive migration, preserves existing transactions.
alter table public.transactions add column if not exists custom_name text not null default '' check (char_length(custom_name)<=80);
alter table public.transactions add column if not exists icon text not null default '' check (char_length(icon)<=32);
