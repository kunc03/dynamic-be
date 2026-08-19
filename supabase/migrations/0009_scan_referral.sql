-- Scan barcode/QR untuk poin (§8 no.8 Camera) — terpisah dari QR lokasi Spin (§11).
create table public.scan_codes (
  code text primary key,
  point_value integer not null default 0,
  active boolean not null default true
);

create table public.scan_logs (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  code text not null references public.scan_codes (code),
  point_awarded integer not null default 0,
  created_at timestamptz not null default now()
);

create index scan_logs_user_day_idx on public.scan_logs (user_id, created_at);

alter table public.scan_codes enable row level security;
alter table public.scan_logs enable row level security;

create policy "scan_codes_write_admin" on public.scan_codes for all using (public.is_admin()) with check (public.is_admin());
-- Format kode valid dicek server-side (RPC verify_scan) — tabel scan_codes
-- sendiri tidak perlu dibaca langsung dari client (bocorkan daftar kode valid).
create policy "scan_codes_no_select" on public.scan_codes for select using (public.is_admin());

create policy "scan_logs_select_own" on public.scan_logs for select using (auth.uid() = user_id or public.is_admin());
create policy "scan_logs_no_direct_write" on public.scan_logs for all using (false) with check (false);

-- Referral codes (§8 no.2 Register).
create table public.referral_codes (
  code text primary key,
  owner_user_id uuid references auth.users (id) on delete set null,
  active boolean not null default true
);

alter table public.referral_codes enable row level security;
create policy "referral_codes_select_active" on public.referral_codes for select using (active);
create policy "referral_codes_write_admin" on public.referral_codes for all using (public.is_admin()) with check (public.is_admin());
