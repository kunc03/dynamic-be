-- Background CONTENT (app-shell) yang bisa diubah admin/superadmin lewat
-- tombol Save di OuterBackgroundButton.vue (dynamic-fe). Ditaruh sebagai
-- kolom tambahan di site_settings (bukan tabel baru) karena sifatnya sama
-- kayak layout_width_mode: satu nilai singleton yang berlaku global buat
-- SEMUA pengunjung, bukan per-halaman (beda dari page_configs.appearance
-- yang per page_key).
alter table public.site_settings
  add column content_bg_mode text not null default 'color'
    check (content_bg_mode in ('color', 'image')),
  add column content_bg_color text,
  add column content_bg_image text;

comment on column public.site_settings.content_bg_color is
  'Hex warna background content (mis. "#0f172a"). NULL = belum pernah di-custom, frontend fallback ke warna tema (--ui-bg).';
comment on column public.site_settings.content_bg_image is
  'Data URL base64 gambar background content. NULL kalau content_bg_mode = ''color''. Sengaja disimpan sebagai data URL (bukan Storage bucket) supaya konsisten sama cara lama (localStorage) & belum perlu setup bucket/upload flow terpisah — pindahkan ke Supabase Storage kalau ukurannya mulai jadi masalah.';

-- RPC khusus (client TIDAK update site_settings langsung buat kolom ini)
-- supaya config_version ikut naik setiap kali background content diganti,
-- konsisten dengan pola publish_page dkk di 0010_functions_core.sql yang
-- selalu bump config_version tiap kali ada perubahan konfigurasi global.
-- Policy site_settings_update_admin (0003) tetap ada buat kolom lain
-- (layout_width_mode) yang belum ada RPC-nya sendiri.
create or replace function public.update_content_background (
  p_mode text,
  p_color text,
  p_image text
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

  if p_mode not in ('color', 'image') then
    raise exception 'invalid p_mode: %', p_mode;
  end if;

  update public.site_settings set
    content_bg_mode = p_mode,
    content_bg_color = p_color,
    content_bg_image = p_image,
    config_version = config_version + 1
  where id = 1;
end;
$$;

-- Grant: dipanggil client lewat supabase.rpc('update_content_background', ...)
-- sebagai role authenticated. Otorisasi sebenarnya (is_admin()) sudah dicek
-- di dalam fungsi di atas — grant ini cuma soal siapa yang boleh MEMANGGIL.
grant execute on function public.update_content_background to authenticated;
