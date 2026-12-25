-- Masroufi 1.5.1: add a separate internal identifier for the new Syrian pound.
-- No balances, existing currency codes, or transaction amounts are modified.
begin;
alter table public.profiles drop constraint if exists profiles_currency_check;
alter table public.profiles add constraint profiles_currency_check
  check (currency in ('USD','SYP','SYP_NEW','TRY','EUR','SAR','QAR','AED','JOD','EGP'));
notify pgrst, 'reload schema';
commit;
