-- Terjemahan KONTEN manual per elemen teks canvas — EN/JA di samping bahasa
-- aslinya (kolom `content` yang sudah ada, migration 0013). BEDA dari string
-- UI "chrome" panel admin (mis. label tombol "Simpan"/"Save") yang
-- diterjemahkan di FRONTEND lewat dynamic-fe/app/i18n.config.ts — kolom ini
-- khusus buat ISI yang admin TULIS SENDIRI di canvas (headline, deskripsi,
-- dst), jadi harus disimpan per baris di database, bukan di file statis.
--
-- Diisi MANUAL oleh admin lewat tombol "Terjemahkan" (ikon i-lucide-languages)
-- di toolbar elemen terpilih, CanvasEditor.vue — SENGAJA bukan auto-translate
-- lewat API pihak ketiga (lihat keputusan arsitektur di percakapan/commit
-- terkait), supaya admin punya kontrol penuh atas nada & istilah yang dipakai
-- per bahasa (mis. nama produk/brand yang gak boleh ikut diterjemahkan
-- otomatis).
--
-- Nullable & default null: elemen yang belum diisi terjemahannya fallback ke
-- `content` (bahasa aslinya) buat locale apa pun di frontend (lihat
-- displayText() di CanvasEditor.vue) — TIDAK ada trigger/constraint yang
-- mewajibkan keduanya terisi.
alter table public.canvas_elements
  add column content_en text,
  add column content_ja text;

comment on column public.canvas_elements.content_en is
  'Terjemahan manual (Inggris) isi elemen teks, diisi admin lewat CanvasEditor.vue. Null = belum diisi, fallback ke `content` di frontend.';
comment on column public.canvas_elements.content_ja is
  'Terjemahan manual (Jepang) isi elemen teks, diisi admin lewat CanvasEditor.vue. Null = belum diisi, fallback ke `content` di frontend.';

-- CREATE OR REPLACE save_canvas_elements (dari migration 0013, terakhir
-- di-update migration 0014 buat font_preset_id) supaya ikut nyimpen
-- content_en/content_ja per elemen. Definisi lain di fungsi ini SAMA persis
-- kayak versi sebelumnya, cuma nambah dua kolom baru.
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

  insert into public.canvas_elements (id, page_key, type, content, content_en, content_ja, pos_x, pos_y, width, height, z_index, font_size, color, font_preset_id)
  select
    coalesce(nullif(elem ->> 'id', '')::uuid, gen_random_uuid()),
    p_page_key,
    elem ->> 'type',
    coalesce(elem ->> 'content', ''),
    nullif(elem ->> 'contentEn', ''),
    nullif(elem ->> 'contentJa', ''),
    coalesce((elem ->> 'x')::numeric, 24),
    coalesce((elem ->> 'y')::numeric, 24),
    coalesce((elem ->> 'width')::numeric, 160),
    coalesce((elem ->> 'height')::numeric, 48),
    coalesce((elem ->> 'zIndex')::integer, 0),
    nullif(elem ->> 'fontSize', '')::integer,
    nullif(elem ->> 'color', ''),
    nullif(elem ->> 'fontPresetId', '')
  from jsonb_array_elements(p_elements) elem
  where elem ->> 'type' in ('text', 'image');

  update public.site_settings set config_version = config_version + 1 where id = 1;
end;
$$;

grant execute on function public.save_canvas_elements to authenticated;
