-- Promote an existing auth user to 'superadmin'.
--
-- Kenapa manual: RLS + column grant di migration 0002_profiles_and_roles.sql
-- sengaja mem-block user biasa mengubah kolom `role` sendiri
-- (`revoke update on public.profiles from authenticated;`). Jadi tidak ada
-- jalur "daftar langsung jadi superadmin" dari halaman /register — role
-- pertama kali harus di-set manual lewat SQL Editor di Supabase Dashboard
-- (jalan sebagai role postgres, bukan lewat client key, sehingga RLS di-bypass).
--
-- Cara pakai:
-- 1. Daftar dulu seperti user biasa lewat /register dengan email yang mau
--    dijadikan superadmin (pakai email asli yang bisa terima konfirmasi,
--    jangan @test.com / @example.com — ditolak validator email Supabase Auth).
-- 2. Ganti 'GANTI_EMAIL_SUPERADMIN' di bawah dengan email yang tadi didaftarkan.
-- 3. Jalankan query ini di Supabase Dashboard -> SQL Editor (bukan lewat app).

update public.profiles
set role = 'superadmin'
where email = 'GANTI_EMAIL_SUPERADMIN';

-- Verifikasi:
select id, email, role from public.profiles where email = 'GANTI_EMAIL_SUPERADMIN';
