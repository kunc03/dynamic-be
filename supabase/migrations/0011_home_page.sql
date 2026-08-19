-- Landing page publik ('/') sebagai halaman fitur tetap baru (pageKey: 'home',
-- klarifikasi flow: root TIDAK boleh redirect otomatis ke /login atau
-- /register — kombinasi rahasia Ctrl+Shift+E hanya diketahui admin tertentu,
-- user biasa masuk lewat tombol "Masuk" di landing page ini).
--
-- Dua hal di migration ini:
--   1) Seed baris page_configs untuk 'home' (kalau belum ada), supaya
--      teksnya bisa diedit lewat Page Settings, sama seperti login/register.
--   2) CREATE OR REPLACE publish_page: menambah pengecekan eksplisit route
--      '/' sebagai reserved route (sebelumnya trim(both '/' from '/') = ''
--      yang TIDAK match array v_reserved manapun, jadi halaman Page Builder
--      bisa tanpa sengaja klaim route '/' dan bentrok dengan landing page
--      ini). Cek frontend (reservedRoutes.ts) saja tidak cukup — endpoint
--      publish_page bisa dipanggil langsung.

insert into public.page_configs (page_key, route, status, enabled, title, appearance, middlewares)
values (
  'home', '/', 'active', true, 'Beranda',
  '{"texts":{"headline":"Selamat Datang di Gacharary","subheadline":"Kumpulkan poin, spin, dan koleksi karakter favoritmu."}}',
  '[]'
)
on conflict (page_key) do nothing;

create or replace function public.publish_page (p_page_key text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.page_configs%rowtype;
  v_normalized_route text;
  v_conflict_key text;
  v_reserved text[] := array[
    'login', 'register', 'dashboard', 'profile', 'prize', 'redeem', 'history',
    'camera', 'pin', 'quiz', 'spin', 'point', 'character', '404', 'maintenance'
  ];
  v_first_segment text;
begin
  if not public.is_superadmin() then
    raise exception 'forbidden: publish requires superadmin' using errcode = '42501';
  end if;

  select * into v_row from public.page_configs where page_key = p_page_key;
  if not found then
    raise exception 'page not found';
  end if;

  v_normalized_route := lower(regexp_replace(coalesce(v_row.draft_route, v_row.route), '/+$', ''));
  if v_normalized_route = '' then
    v_normalized_route := '/';
  end if;
  v_first_segment := split_part(trim(both '/' from v_normalized_route), '/', 1);

  -- Reserved routes (§5.4): diturunkan dari gabungan slug halaman fitur tetap,
  -- halaman sistem, dan prefix admin/api/preview, DITAMBAH route '/' itu
  -- sendiri (dipakai halaman fitur tetap 'home', §5.4 tambahan) — trim(both
  -- '/' from '/') menghasilkan string kosong yang tidak match v_reserved,
  -- jadi harus dicek terpisah supaya halaman Page Builder tidak bisa klaim
  -- root. Cek ini HANYA berlaku untuk halaman hasil Page Builder — halaman
  -- fitur tetap (login, dashboard, home, dst.) justru PEMILIK sah slug/route
  -- tsb dan tetap harus bisa publish appearance/middleware-nya sendiri.
  if v_row.is_page_builder_page and (
    v_normalized_route = '/' or
    (trim(both '/' from v_normalized_route) = any (v_reserved)) or v_first_segment in ('admin', 'api', 'preview')
  ) then
    raise exception 'route_conflict: "%" adalah reserved route', v_normalized_route using errcode = 'P0001';
  end if;

  select page_key into v_conflict_key
  from public.page_configs
  where status = 'active'
    and page_key <> p_page_key
    and lower(regexp_replace(route, '/+$', '')) = v_normalized_route
  limit 1;

  if v_conflict_key is not null then
    raise exception 'route_conflict: route sudah dipakai halaman "%"', v_conflict_key using errcode = 'P0001';
  end if;

  -- Snapshot versi SEBELUM ditimpa (§4.3 versioning dasar untuk rollback).
  insert into public.page_config_versions (page_key, version, snapshot)
  values (p_page_key, v_row.published_version, to_jsonb(v_row));

  update public.page_configs set
    title = coalesce(v_row.draft_title, v_row.title),
    route = coalesce(v_row.draft_route, v_row.route),
    appearance = coalesce(v_row.draft_appearance, v_row.appearance),
    blocks = coalesce(v_row.draft_blocks, v_row.blocks),
    middlewares = coalesce(v_row.draft_middlewares, v_row.middlewares),
    schedule = coalesce(v_row.draft_schedule, v_row.schedule),
    status = 'active',
    published_version = v_row.published_version + 1,
    draft_title = null, draft_appearance = null, draft_blocks = null,
    draft_middlewares = null, draft_schedule = null, draft_route = null,
    updated_at = now()
  where page_key = p_page_key;

  update public.site_settings set config_version = config_version + 1 where id = 1;
end;
$$;
