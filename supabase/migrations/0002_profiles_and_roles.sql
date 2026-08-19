-- Profiles + dua tingkat role admin (§11 asumsi: admin & superadmin, terpisah
-- dari user biasa, ditegakkan lewat RLS + pengecekan role di Edge Function).
create type public.app_role as enum ('user', 'admin', 'superadmin');

create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  name text not null default '',
  email text not null default '',
  phone text,
  avatar_url text,
  role public.app_role not null default 'user',
  exp integer not null default 0,
  level integer not null default 1,
  next_level_exp integer not null default 100,
  point_balance integer not null default 0,
  -- PIN keamanan (§8 no.9): hash tersimpan, TIDAK pernah dikirim ke client.
  pin_hash text,
  pin_verified_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Trigger: buat baris profiles otomatis saat user baru signup (Supabase Auth).
create function public.handle_new_user ()
returns trigger
language plpgsql
security definer set search_path = public
as $$
begin
  insert into public.profiles (id, name, email, phone)
  values (
    new.id,
    coalesce(new.raw_user_meta_data ->> 'name', ''),
    new.email,
    new.raw_user_meta_data ->> 'phone'
  );
  return new;
end;
$$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user ();

-- Helper SECURITY DEFINER supaya policy tabel lain bisa cek role tanpa
-- terjebak recursive RLS pada tabel profiles itu sendiri.
create function public.current_role ()
returns public.app_role
language sql
security definer
stable
set search_path = public
as $$
  select role from public.profiles where id = auth.uid();
$$;

create function public.is_admin ()
returns boolean
language sql
security definer
stable
as $$
  select public.current_role() in ('admin', 'superadmin');
$$;

create function public.is_superadmin ()
returns boolean
language sql
security definer
stable
as $$
  select public.current_role() = 'superadmin';
$$;

alter table public.profiles enable row level security;

create policy "profiles_select_own_or_admin"
  on public.profiles for select
  using (auth.uid() = id or public.is_admin());

create policy "profiles_update_own"
  on public.profiles for update
  using (auth.uid() = id)
  with check (auth.uid() = id);

-- Column-level grants (§5.6 semangat "endpoint tetap wajib mengotorisasi ulang
-- di server"): user login HANYA boleh mengubah field profil dasar lewat
-- client SDK langsung. role/exp/level/point_balance/pin_* cuma boleh berubah
-- lewat RPC SECURITY DEFINER (mis. verify_pin, set_pin, redeem_prize, dan
-- fungsi yang dipanggil spin-roll) yang berjalan sebagai definer, bukan lewat
-- update langsung dari client — RLS di atas tidak cukup sendirian di sini.
revoke update on public.profiles from authenticated;
grant update (name, phone, avatar_url) on public.profiles to authenticated;
