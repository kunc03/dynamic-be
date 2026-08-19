-- Prizes + eligibility per item (§8 no.6 Redeem, §8.17 Kelola Katalog Hadiah,
-- §6.3 reuse Access Gate Engine).
create table public.prizes (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  description text,
  image_url text,
  point_cost integer not null default 0,
  stock integer not null default 0,
  active boolean not null default true
);

-- eligibility per prize (§6.3): { operator, conditions: [{type, params}], groups: [...] }.
-- Prize tanpa baris di sini dianggap terbuka untuk semua (§8.17 validasi disarankan).
create table public.prize_eligibility_rules (
  prize_id uuid primary key references public.prizes (id) on delete cascade,
  rule jsonb not null
);

create table public.redemptions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  prize_id uuid not null references public.prizes (id),
  point_spent integer not null,
  shipping_info jsonb not null default '{}'::jsonb,
  status text not null default 'pending' check (status in ('pending', 'processing', 'shipped', 'completed', 'cancelled')),
  created_at timestamptz not null default now()
);

alter table public.prizes enable row level security;
alter table public.prize_eligibility_rules enable row level security;
alter table public.redemptions enable row level security;

create policy "prizes_select_all" on public.prizes for select using (true);
create policy "prizes_write_admin" on public.prizes for all using (public.is_admin()) with check (public.is_admin());

create policy "prize_eligibility_select_all" on public.prize_eligibility_rules for select using (true);
create policy "prize_eligibility_write_admin" on public.prize_eligibility_rules for all using (public.is_admin()) with check (public.is_admin());

create policy "redemptions_select_own" on public.redemptions for select using (auth.uid() = user_id or public.is_admin());
-- Ditulis lewat RPC redeem_prize (atomicity poin & stok, §3.4), bukan insert langsung.
create policy "redemptions_no_direct_write" on public.redemptions for all using (false) with check (false);
