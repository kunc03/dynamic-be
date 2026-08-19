-- Background HEADER & FOOTER (global, singleton) — dikontrol admin lewat
-- panel background di SectionVisibilityButton.vue (dynamic-fe), sama
-- prinsipnya kayak content_bg_* (migration 0012) tapi terpisah per section
-- karena header/footer punya background sendiri-sendiri, independen dari
-- background content di antaranya.
alter table public.site_settings
  add column header_bg_mode text not null default 'color'
    check (header_bg_mode in ('color', 'image')),
  add column header_bg_color text,
  add column header_bg_image text,
  add column footer_bg_mode text not null default 'color'
    check (footer_bg_mode in ('color', 'image')),
  add column footer_bg_color text,
  add column footer_bg_image text;

comment on column public.site_settings.header_bg_color is
  'Hex warna background header (mis. "#0f172a"). NULL = belum pernah di-custom, frontend biarin transparan (nembus ke background content di belakangnya).';
comment on column public.site_settings.header_bg_image is
  'Data URL base64 gambar background header. NULL kalau header_bg_mode = ''color''. Sama pola penyimpanan kayak content_bg_image (0012) — data URL langsung, bukan Storage bucket.';
comment on column public.site_settings.footer_bg_color is
  'Sama kayak header_bg_color, buat footer.';
comment on column public.site_settings.footer_bg_image is
  'Sama kayak header_bg_image, buat footer.';

-- Signature RPC berubah (nambah 6 param background) dibanding versi
-- 0015 — drop dulu versi lama biar gak ninggalin overload nganggur di
-- database (create or replace TIDAK menimpa fungsi kalau daftar
-- parameternya beda, malah bikin fungsi baru terpisah).
drop function if exists public.save_section_visibility (boolean, boolean);

create or replace function public.save_section_visibility (
  p_header_visible boolean,
  p_footer_visible boolean,
  p_header_bg_mode text,
  p_header_bg_color text,
  p_header_bg_image text,
  p_footer_bg_mode text,
  p_footer_bg_color text,
  p_footer_bg_image text
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.is_admin() then
    raise exception 'forbidden: requires admin' using errcode = '42501';
  end if;

  if p_header_bg_mode not in ('color', 'image') then
    raise exception 'invalid p_header_bg_mode: %', p_header_bg_mode;
  end if;

  if p_footer_bg_mode not in ('color', 'image') then
    raise exception 'invalid p_footer_bg_mode: %', p_footer_bg_mode;
  end if;

  update public.site_settings set
    header_visible = p_header_visible,
    footer_visible = p_footer_visible,
    header_bg_mode = p_header_bg_mode,
    header_bg_color = p_header_bg_color,
    header_bg_image = p_header_bg_image,
    footer_bg_mode = p_footer_bg_mode,
    footer_bg_color = p_footer_bg_color,
    footer_bg_image = p_footer_bg_image,
    config_version = config_version + 1
  where id = 1;
end;
$$;

grant execute on function public.save_section_visibility to authenticated;
