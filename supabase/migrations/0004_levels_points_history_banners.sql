-- Levels (§8 no.5 Prize) — daftar syarat EXP & reward per level, dikelola admin.
create table public.levels (
  level integer primary key,
  exp_required integer not null,
  rewards text not null default ''
);

alter table public.levels enable row level security;
create policy "levels_select_all" on public.levels for select using (true);
create policy "levels_write_admin" on public.levels for all using (public.is_admin()) with check (public.is_admin());

-- Point rules (§8 no.12 Point) — aturan pemberian poin per aktivitas, dikelola admin.
create table public.point_rules (
  id uuid primary key default gen_random_uuid(),
  activity text not null,
  point_awarded integer not null
);

alter table public.point_rules enable row level security;
create policy "point_rules_select_all" on public.point_rules for select using (true);
create policy "point_rules_write_admin" on public.point_rules for all using (public.is_admin()) with check (public.is_admin());

-- Banners (§8 no.3 Dashboard) — banner/promo yang bisa diatur admin.
create table public.banners (
  id uuid primary key default gen_random_uuid(),
  image_url text not null,
  href text,
  active boolean not null default true,
  order_index integer not null default 0,
  start_date timestamptz,
  end_date timestamptz
);

alter table public.banners enable row level security;
create policy "banners_select_active" on public.banners for select using (active or public.is_admin());
create policy "banners_write_admin" on public.banners for all using (public.is_admin()) with check (public.is_admin());

-- History (§8 no.7) — riwayat aktivitas & transaksi poin user, sumber
-- kebenaran ditulis lewat RPC (redeem_prize, spin-roll, submit_quiz, verify_scan),
-- bukan insert langsung dari client.
create table public.history (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  type text not null check (type in ('point_in', 'point_out', 'redeem', 'spin', 'quiz', 'scan')),
  description text not null,
  amount integer,
  metadata jsonb default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index history_user_created_idx on public.history (user_id, created_at desc);

alter table public.history enable row level security;
create policy "history_select_own" on public.history for select using (auth.uid() = user_id or public.is_admin());
create policy "history_no_direct_write" on public.history for all using (false) with check (false);
