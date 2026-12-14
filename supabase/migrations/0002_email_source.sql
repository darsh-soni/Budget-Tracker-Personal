-- Allow transactions captured from bank alert emails (Gmail Apps Script → wallet function).
alter table public.transactions drop constraint if exists transactions_source_check;
alter table public.transactions
  add constraint transactions_source_check check (source in ('wallet', 'manual', 'import', 'email'));
