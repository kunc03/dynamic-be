-- Dua kontrol tambahan buat header & footer (di panel
-- SectionVisibilityButton.vue, dynamic-fe):
--   1. Tinggi kotak header/footer BISA DIATUR admin (dulu fixed 88px hardcode
--      di komponen, sekarang kolom database — sama pola singleton kayak
--      header_visible dkk, lihat migration 0015/0016).
--   2. Toggle "boleh meluber keluar kotak" — defaultnya TETAP di-clip
--      (overflow: hidden, lihat fix migration sebelumnya soal elemen gede
--      numpuk sama canvas lain), tapi admin bisa MATIIN clip-nya kalau
--      sengaja mau bikin elemen (mis. gambar hero) yang visualnya nongol
--      keluar dari kotak header/footer, dengan risiko sadar bisa numpuk
--      sama canvas di sebelahnya (makanya default-nya AMAN/on, bukan off).
alter table public.site_settings
  add column header_height integer not null default 88
    check (header_height > 0),
  add column footer_height integer not null default 88
    check (footer_height > 0),
  add column header_clip_overflow boolean not null default true,
  add column footer_clip_overflow boolean not null default true;

comment on column public.site_settings.header_height is
  'Tinggi kotak header dalam px. Elemen canvas di dalamnya tetap posisi bebas (x/y absolut) — ganti tinggi ini gak otomatis mindahin elemen yang udah ada, cuma ngubah batas kotaknya.';
comment on column public.site_settings.footer_height is
  'Sama kayak header_height, buat footer.';
comment on column public.site_settings.header_clip_overflow is
  'True (default) = elemen yang lebih gede dari header_height DIPOTONG biar gak numpuk sama canvas content di bawahnya. False = admin sengaja izinin elemen nongol keluar kotak (mis. gambar hero) — bisa numpuk sama canvas sebelah, itu resiko yang disadari admin.';
comment on column public.site_settings.footer_clip_overflow is
  'Sama kayak header_clip_overflow, buat footer.';

-- Signature RPC berubah lagi (nambah 4 param) — drop dulu versi lama (0016)
-- biar gak ninggalin overload nganggur.
drop function if exists public.save_section_visibility (
  boolean, boolean, text, text, text, text, text, text
);

create or replace function public.save_section_visibility (
  p_header_visible boolean,
  p_footer_visible boolean,
  p_header_bg_mode text,
  p_header_bg_color text,
  p_header_bg_image text,
  p_footer_bg_mode text,
  p_footer_bg_color text,
  p_footer_bg_image text,
  p_header_height integer,
  p_footer_height integer,
  p_header_clip_overflow boolean,
  p_footer_clip_overflow boolean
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

  if p_header_height <= 0 or p_footer_height <= 0 then
    raise exception 'header/footer height must be positive';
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
    header_height = p_header_height,
    footer_height = p_footer_height,
    header_clip_overflow = p_header_clip_overflow,
    footer_clip_overflow = p_footer_clip_overflow,
    config_version = config_version + 1
  where id = 1;
end;
$$;

grant execute on function public.save_section_visibility to authenticated;
