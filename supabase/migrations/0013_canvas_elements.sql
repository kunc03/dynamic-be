-- Elemen teks/gambar posisi-bebas ("canvas") yang bisa ditambah, digeser,
-- di-resize, & diedit isinya oleh admin/superadmin lewat CanvasEditor.vue
-- (dynamic-fe) — beda dari `page_configs.blocks` (project `fe`, sistem block
-- terurut kayak Header/dst dengan `props`), ini murni posisi bebas (x/y/
-- width/height dalam px, relatif ke `.app-shell` yang lebarnya tetap
-- 390px — lihat --app-mobile-width di main.css — jadi gak perlu unit persen).
--
-- Satu halaman (page_key) bisa punya banyak elemen. Disimpan sebagai tabel
-- terpisah (bukan kolom jsonb di site_settings) karena jumlahnya dinamis
-- (nambah/hapus elemen kapan aja), beda sifatnya dari site_settings yang
-- singleton.
create table public.canvas_elements (
  id uuid primary key default gen_random_uuid(),
  page_key text not null default 'home',
  type text not null check (type in ('text', 'image')),
  -- text: isi teksnya langsung. image: data URL base64 (sama kayak
  -- content_bg_image di migration 0012 — belum pakai Storage bucket).
  content text not null default '',
  pos_x numeric not null default 24,
  pos_y numeric not null default 24,
  width numeric not null default 160,
  height numeric not null default 48,
  z_index integer not null default 0,
  -- Khusus type='text', nullable & gak dipakai type='image'.
  font_size integer,
  color text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index canvas_elements_page_key_idx on public.canvas_elements (page_key, z_index);

alter table public.canvas_elements enable row level security;

-- Publik boleh baca semua (buat nampilin elemen di halaman), admin nulis
-- lewat RPC di bawah (bukan insert/update/delete langsung) supaya
-- config_version ikut naik & seluruh list satu halaman konsisten ke-replace
-- sekaligus — konsisten sama pola page_configs_no_direct_write (0003).
create policy "canvas_elements_select_all" on public.canvas_elements for select using (true);
create policy "canvas_elements_no_direct_write" on public.canvas_elements for all using (false) with check (false);

-- Simpan SELURUH elemen satu halaman sekaligus (replace-all per page_key),
-- dipanggil dari tombol Save di frontend (lihat canvasElements.ts) tiap
-- kali draft canvas di-commit. p_elements formatnya array of object:
-- [{id?, type, content, x, y, width, height, zIndex, fontSize?, color?}, ...]
-- id opsional — elemen baru (dari "Add Text"/"Add Image" di sisi client)
-- belum punya id UUID asli, jadi di-generate ulang di server.
create or replace function public.save_canvas_elements (p_page_key text, p_elements jsonb)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.is_admin() then
    raise exception 'forbidden: requires admin' using errcode = '42501';
  end if;

  delete from public.canvas_elements where page_key = p_page_key;

  insert into public.canvas_elements (id, page_key, type, content, pos_x, pos_y, width, height, z_index, font_size, color)
  select
    coalesce(nullif(elem ->> 'id', '')::uuid, gen_random_uuid()),
    p_page_key,
    elem ->> 'type',
    coalesce(elem ->> 'content', ''),
    coalesce((elem ->> 'x')::numeric, 24),
    coalesce((elem ->> 'y')::numeric, 24),
    coalesce((elem ->> 'width')::numeric, 160),
    coalesce((elem ->> 'height')::numeric, 48),
    coalesce((elem ->> 'zIndex')::integer, 0),
    nullif(elem ->> 'fontSize', '')::integer,
    nullif(elem ->> 'color', '')
  from jsonb_array_elements(p_elements) elem
  where elem ->> 'type' in ('text', 'image');

  update public.site_settings set config_version = config_version + 1 where id = 1;
end;
$$;

grant execute on function public.save_canvas_elements to authenticated;
