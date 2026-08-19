-- Aksi OnClick per elemen canvas (teks/gambar) — mis. 'translate' buat buka dropdown
-- pilihan bahasa (ID/EN/JA), atau aksi interaktif lainnya saat elemen diklik oleh pengunjung.
--
-- Nullable & default null: elemen tanpa aksi OnClick (default) berperilaku statis/dekorasi biasa.
alter table public.canvas_elements
  add column on_click_action text;

comment on column public.canvas_elements.on_click_action is
  'Aksi saat elemen diklik oleh pengunjung (mis. "translate", null/none).';

-- CREATE OR REPLACE save_canvas_elements supaya ikut nyimpen on_click_action per elemen.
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

  insert into public.canvas_elements (id, page_key, type, content, content_en, content_ja, pos_x, pos_y, width, height, z_index, font_size, color, font_preset_id, on_click_action)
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
    nullif(elem ->> 'fontPresetId', ''),
    nullif(elem ->> 'onClickAction', '')
  from jsonb_array_elements(p_elements) elem
  where elem ->> 'type' in ('text', 'image');

  update public.site_settings set config_version = config_version + 1 where id = 1;
end;
$$;

grant execute on function public.save_canvas_elements to authenticated;
