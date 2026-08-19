-- Character (§8 no.13) — koleksi karakter dari hasil spin/gacha.
create table public.characters (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  image_url text,
  rarity text not null default 'common',
  description text
);

create table public.user_characters (
  user_id uuid not null references auth.users (id) on delete cascade,
  character_id uuid not null references public.characters (id) on delete cascade,
  obtained_at timestamptz not null default now(),
  primary key (user_id, character_id)
);

alter table public.characters enable row level security;
alter table public.user_characters enable row level security;

create policy "characters_select_all" on public.characters for select using (true);
create policy "characters_write_admin" on public.characters for all using (public.is_admin()) with check (public.is_admin());

create policy "user_characters_select_own" on public.user_characters for select using (auth.uid() = user_id or public.is_admin());
-- Ditulis lewat spin-roll Edge Function (service role), bukan insert langsung dari client.
create policy "user_characters_no_direct_write" on public.user_characters for all using (false) with check (false);
