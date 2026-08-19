-- Preset tipografi ("Primary font", "Secondary font", dst) yang bisa
-- ditambah/diedit admin lewat FontPresetsButton.vue (dynamic-fe), supaya
-- elemen teks canvas (canvas_elements, migration 0013) bisa nge-refer ke
-- SATU definisi font terpusat alih-alih tiap elemen nyimpen font
-- family/size/weight sendiri-sendiri. Efeknya: admin ubah definisi preset
-- "Primary" sekali → SEMUA elemen teks yang pakai preset itu ikut berubah
-- (referensi, bukan salinan nilai).
--
-- Disimpan sebagai kolom jsonb di site_settings (bukan tabel sendiri) karena
-- jumlah presetnya kecil & sifatnya singleton-config, sama kayak
-- content_bg_* (migration 0012) — bukan data per-baris yang tumbuh gede.
-- Bentuk tiap elemen array: {id, name, fontFamily, fontSize, fontWeight}.
alter table public.site_settings
  add column font_presets jsonb not null default '[]'::jsonb;

comment on column public.site_settings.font_presets is
  'Array preset tipografi: [{id, name, fontFamily, fontSize, fontWeight}, ...]. Direferensi oleh canvas_elements.font_preset_id (lihat kolom di bawah) — BUKAN disalin ke tiap elemen, supaya ubah satu preset otomatis berlaku ke semua elemen yang pakai.';

create or replace function public.save_font_presets (p_presets jsonb)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.is_admin() then
    raise exception 'forbidden: requires admin' using errcode = '42501';
  end if;

  update public.site_settings set
    font_presets = p_presets,
    config_version = config_version + 1
  where id = 1;
end;
$$;

grant execute on function public.save_font_presets to authenticated;

-- Elemen teks canvas nge-refer ke preset lewat id-nya (id yang di-generate
-- CLIENT-side, lihat fontPresets.ts — bukan uuid dari server, karena
-- font_presets cuma jsonb array, bukan tabel dengan primary key sendiri).
-- Nullable: elemen tanpa preset (font_preset_id null) fallback ke default
-- tetap (16px, weight normal) di frontend (lihat CanvasEditor.vue).
alter table public.canvas_elements
  add column font_preset_id text;

-- CREATE OR REPLACE save_canvas_elements (dari migration 0013) supaya ikut
-- nyimpen font_preset_id per elemen. Definisi lain di fungsi ini SAMA
-- persis kayak versi sebelumnya, cuma nambah satu kolom.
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

  insert into public.canvas_elements (id, page_key, type, content, pos_x, pos_y, width, height, z_index, font_size, color, font_preset_id)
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
    nullif(elem ->> 'color', ''),
    nullif(elem ->> 'fontPresetId', '')
  from jsonb_array_elements(p_elements) elem
  where elem ->> 'type' in ('text', 'image');

  update public.site_settings set config_version = config_version + 1 where id = 1;
end;
$$;

grant execute on function public.save_canvas_elements to authenticated;
