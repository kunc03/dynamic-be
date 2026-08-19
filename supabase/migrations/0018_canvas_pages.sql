-- Daftar halaman TAMBAHAN (multi-page) buat project `dynamic-fe` — tiap
-- baris di sini = satu halaman publik tambahan di path /<slug>, dibuat
-- admin lewat panel "Halaman" (PagesPanel.vue). Halaman 'home' (root "/")
-- SENGAJA gak punya baris di sini — dia bawaan aplikasi (page_key='home'
-- selalu ada, lihat app/pages/index.vue di dynamic-fe).
--
-- Isi tiap halaman (elemen teks/gambar canvas-nya) TETAP disimpan di
-- `canvas_elements` (migration 0013) pakai page_key = slug halaman ini —
-- tabel ini cuma daftar "halaman apa aja yang ada & judulnya apa".
--
-- PENTING — ini SENGAJA terpisah dari `page_configs` (migration 0003,
-- dipakai project `fe` buat sistem Page Builder block-based dengan
-- draft/publish/rollback via publish_page/rollback_page). Beda sifatnya,
-- sama seperti `canvas_elements` sengaja dipisah dari `page_configs.blocks`
-- (lihat komentar migration 0013_canvas_elements.sql). `page_configs`
-- SUDAH punya function bernama `create_page(p_title, p_route)` — tapi itu
-- KHUSUS superadmin, page_key-nya di-random generate, & nyeed `blocks`
-- ala Page Builder yang gak pernah dirender dynamic-fe. Makanya tabel &
-- function di sini dikasih nama BEDA (`canvas_pages` / `create_canvas_page`)
-- supaya gak collision/gak sengaja nimpa function project `fe`.
--
-- Route tetap dicek jangan sampai bentrok sama route reserved & route
-- yang sudah dipakai `page_configs` (project `fe`) — lihat dalam function
-- create_canvas_page di bawah — karena dua project ini share satu domain
-- yang sama (lihat catatan reserved-route "/" buat 'home' di migration
-- 0011_home_page.sql).
create table if not exists public.canvas_pages (
  id uuid primary key default gen_random_uuid(),

  -- slug jadi path (/<slug>) SEKALIGUS page_key buat canvas_elements —
  -- kebab-case huruf kecil/angka biar aman jadi bagian URL. 'home',
  -- '__header__', '__footer__' sudah dipakai page_key khusus di frontend
  -- (lihat HEADER_PAGE_KEY/FOOTER_PAGE_KEY di canvasElements.ts) jadi
  -- gak boleh dipakai ulang di sini.
  slug text unique not null
    check (
      slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$'
      and slug not in ('home', '__header__', '__footer__')
    ),

  title text not null,
  created_at timestamptz not null default now()
);

alter table public.canvas_pages enable row level security;

-- Publik boleh BACA daftar halaman (dipakai buat resolve route pas
-- pengunjung buka /<slug>, lihat app/pages/[slug].vue, & buat nampilin
-- daftar navigasi di PagesPanel.vue). Nulis CUMA lewat RPC di bawah,
-- konsisten sama pola canvas_elements_no_direct_write (0013) &
-- page_configs_no_direct_write (0003).
create policy "canvas_pages_select_all" on public.canvas_pages for select using (true);
create policy "canvas_pages_no_direct_write" on public.canvas_pages for all using (false) with check (false);

-- Nambah halaman baru — SECURITY DEFINER, cek is_admin() sendiri (BUKAN
-- is_superadmin() — beda dari create_page/publish_page punya `fe` yang
-- superadmin-only — di dynamic-fe semua tool admin/edit-mode konsisten
-- cuma butuh is_admin(), lihat save_canvas_elements/
-- update_content_background di 0012/0013).
--
-- Route dicek dobel biar gak bentrok sama sistem LAIN yang share domain
-- sama: (1) daftar reserved route punya project `fe` (disalin dari
-- v_reserved di publish_page, migration 0010/0011), (2) route yang UDAH
-- ADA & aktif/draft di page_configs milik project `fe`. Kalau salah satu
-- ke-detect, tolak — biar admin dynamic-fe gak bisa gak sengaja klaim
-- route punya halaman fitur tetap/Page Builder punya `fe`.
create or replace function public.create_canvas_page (p_slug text, p_title text)
returns public.canvas_pages
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.canvas_pages;
  v_normalized text;
  v_reserved text[] := array[
    'home', 'login', 'register', 'dashboard', 'profile', 'prize', 'redeem',
    'history', 'camera', 'pin', 'quiz', 'spin', 'point', 'character',
    '404', 'maintenance', 'admin', 'api', 'preview'
  ];
  v_conflict_key text;
begin
  if not public.is_admin() then
    raise exception 'forbidden: requires admin' using errcode = '42501';
  end if;

  v_normalized := lower(p_slug);

  if v_normalized = any (v_reserved) then
    raise exception 'route_conflict: "%" adalah reserved route', p_slug using errcode = 'P0001';
  end if;

  select page_key into v_conflict_key
  from public.page_configs
  where lower(regexp_replace(coalesce(draft_route, route), '/+$', '')) = '/' || v_normalized
  limit 1;

  if v_conflict_key is not null then
    raise exception 'route_conflict: route "/%" sudah dipakai halaman "%" (project fe)', v_normalized, v_conflict_key using errcode = 'P0001';
  end if;

  insert into public.canvas_pages (slug, title)
  values (p_slug, p_title)
  returning * into v_row;

  -- Konsisten sama pola publish_page/update_content_background dkk — tiap
  -- kali ada perubahan konfigurasi global, bump config_version.
  update public.site_settings set config_version = config_version + 1 where id = 1;

  return v_row;
end;
$$;

grant execute on function public.create_canvas_page to authenticated;
