-- Toggle tampil/sembunyiin header & footer GLOBAL (dikelola admin lewat
-- SectionVisibilityButton.vue di dynamic-fe). Disimpan sebagai kolom di
-- site_settings (singleton config, id=1) — sama polanya kayak
-- content_bg_* (migration 0012) & font_presets (migration 0014).
--
-- Isi elemen header/footer sendiri TIDAK butuh tabel/kolom baru — dipakein
-- tabel `canvas_elements` yang udah ada (migration 0013/0014), cuma dengan
-- page_key KHUSUS '__header__'/'__footer__' (lihat HEADER_PAGE_KEY/
-- FOOTER_PAGE_KEY di app/stores/canvasElements.ts) alih-alih page_key
-- halaman beneran kayak 'home' — jadi otomatis GLOBAL (dipakai/ditampilin
-- di semua halaman lewat SiteHeader.vue/SiteFooter.vue), bukan per-halaman.
alter table public.site_settings
  add column header_visible boolean not null default true,
  add column footer_visible boolean not null default true;

comment on column public.site_settings.header_visible is
  'Kalau false, header disembunyikan dari pengunjung biasa — admin yang lagi edit mode tetap bisa lihat & edit isinya.';
comment on column public.site_settings.footer_visible is
  'Sama kayak header_visible, buat footer.';

create or replace function public.save_section_visibility (p_header_visible boolean, p_footer_visible boolean)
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
    header_visible = p_header_visible,
    footer_visible = p_footer_visible,
    config_version = config_version + 1
  where id = 1;
end;
$$;

grant execute on function public.save_section_visibility to authenticated;
