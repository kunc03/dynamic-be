-- site_settings: singleton layoutWidthMode global + configVersion (§5.12, §7.2).
create table public.site_settings (
  id integer primary key default 1 check (id = 1),
  layout_width_mode text not null default 'mobileLocked' check (layout_width_mode in ('responsive', 'mobileLocked')),
  config_version integer not null default 1
);
insert into public.site_settings (id, layout_width_mode, config_version) values (1, 'mobileLocked', 1);

alter table public.site_settings enable row level security;
create policy "site_settings_select_all" on public.site_settings for select using (true);
create policy "site_settings_update_admin" on public.site_settings for update using (public.is_admin());

-- page_configs: Page Schema (§4.2, §5.3) — satu baris per halaman, baik
-- halaman fitur tetap maupun hasil Page Builder.
create table public.page_configs (
  page_key text primary key,
  route text not null unique,
  status text not null default 'draft' check (status in ('draft', 'active')),
  enabled boolean not null default true,
  title text not null default '',
  appearance jsonb not null default '{}'::jsonb,
  blocks jsonb not null default '[]'::jsonb,
  middlewares jsonb not null default '[]'::jsonb,
  schedule jsonb,
  limits jsonb,
  -- Field draft yang sedang diedit, dipisah dari kolom "live" di atas supaya
  -- publish (§4.3, §5.4) bisa atomic: copy draft_* -> kolom live sekaligus
  -- bump config_version, tanpa halaman publik ikut berubah di tengah proses edit.
  draft_title text,
  draft_appearance jsonb,
  draft_blocks jsonb,
  draft_middlewares jsonb,
  draft_schedule jsonb,
  draft_route text,
  is_page_builder_page boolean not null default false,
  published_version integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index page_configs_route_idx on public.page_configs (lower(route));

-- Snapshot versi tiap kali publish (§4.3 "versioning dasar... bisa rollback
-- ke versi terakhir") — bukan full history/diff viewer, cukup satu snapshot
-- sebelumnya per halaman untuk rollback sederhana.
create table public.page_config_versions (
  id uuid primary key default gen_random_uuid(),
  page_key text not null references public.page_configs (page_key) on delete cascade,
  version integer not null,
  snapshot jsonb not null,
  created_at timestamptz not null default now()
);

alter table public.page_configs enable row level security;
alter table public.page_config_versions enable row level security;

-- Publik hanya boleh baca halaman yang sudah active (dipakai configStore.fetchAll, §7.2).
-- Admin/superadmin boleh baca semua termasuk draft (Admin Config Page §4, Page Builder §5).
create policy "page_configs_select_public_active"
  on public.page_configs for select
  using (status = 'active' or public.is_admin());

-- Perubahan struktural (INSERT/DELETE/UPDATE langsung) dibatasi ke RPC
-- SECURITY DEFINER (save_page_config_draft, publish_page, dst, §0010) supaya
-- konsistensi versioning & validasi konflik route (§5.4) tidak bisa dilewati
-- lewat update langsung dari client.
create policy "page_configs_no_direct_write"
  on public.page_configs for all
  using (false)
  with check (false);

create policy "page_config_versions_select_admin"
  on public.page_config_versions for select
  using (public.is_admin());
