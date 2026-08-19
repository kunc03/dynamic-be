-- Spin locations (§8.16) — tiap lokasi punya pool hadiah sendiri dengan bobot.
create table public.spin_locations (
  slug text primary key,
  name text not null,
  active boolean not null default true,
  spin_cost integer not null default 10, -- default global, bisa override (§8 no.11 "Biaya spin... dapat di-override per lokasi")
  daily_limit integer not null default 5,
  access_rules jsonb not null default '{"operator":"OR","conditions":[]}'::jsonb -- conditionGroup (§6.1)
);

create table public.spin_location_rewards (
  id uuid primary key default gen_random_uuid(),
  location_slug text not null references public.spin_locations (slug) on delete cascade,
  reward_type text not null check (reward_type in ('character', 'point', 'exp', 'empty')),
  label text not null,
  -- value: karakter -> character_id (text uuid), point/exp -> jumlah (disimpan sebagai text supaya satu kolom fleksibel untuk 3 tipe).
  value text,
  weight integer not null default 1,
  active boolean not null default true
);

create table public.spin_rolls (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  location_slug text not null references public.spin_locations (slug),
  reward_id uuid references public.spin_location_rewards (id),
  reward_type text not null,
  reward_label text not null,
  created_at timestamptz not null default now()
);

create index spin_rolls_user_day_idx on public.spin_rolls (user_id, created_at);

alter table public.spin_locations enable row level security;
alter table public.spin_location_rewards enable row level security;
alter table public.spin_rolls enable row level security;

create policy "spin_locations_select_all" on public.spin_locations for select using (true);
create policy "spin_locations_write_admin" on public.spin_locations for all using (public.is_admin()) with check (public.is_admin());

-- PENTING (§8.16 catatan keamanan, §6.2): publik hanya boleh melihat label &
-- tipe hadiah, TIDAK BOLEH melihat weight asli. Dibatasi lewat view di bawah;
-- select langsung ke tabel dikunci ke admin saja.
create policy "spin_location_rewards_select_admin_only"
  on public.spin_location_rewards for select
  using (public.is_admin());
create policy "spin_location_rewards_write_admin"
  on public.spin_location_rewards for all
  using (public.is_admin()) with check (public.is_admin());

-- SENGAJA TIDAK security_invoker (lihat catatan di quiz_questions_public,
-- §0005) — view ini berjalan sebagai owner supaya user biasa tetap bisa baca
-- label/tipe hadiah tanpa terblokir RLS "admin only" pada tabel dasarnya,
-- tanpa pernah mengekspos kolom weight.
create view public.spin_location_rewards_public
  as select id, location_slug, reward_type, label from public.spin_location_rewards where active = true;

grant select on public.spin_location_rewards_public to authenticated, anon;

create policy "spin_rolls_select_own" on public.spin_rolls for select using (auth.uid() = user_id or public.is_admin());
-- Ditulis HANYA oleh Edge Function spin-roll (service role) — weighted random
-- roll wajib server-side (§6.2), tidak pernah lewat client langsung.
create policy "spin_rolls_no_direct_write" on public.spin_rolls for all using (false) with check (false);
