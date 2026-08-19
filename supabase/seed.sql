-- Data awal untuk 13 halaman fitur + halaman sistem (§8) supaya Admin Config
-- Page & aplikasi fe punya sesuatu untuk ditampilkan begitu `supabase db reset`
-- / `supabase start` dijalankan. Nilai appearance.texts di sini dibaca oleh
-- halaman fe yang bersangkutan (mis. login.vue, register.vue, redeem.vue).

insert into public.page_configs (page_key, route, status, enabled, title, appearance, middlewares) values
  ('home', '/', 'active', true, 'Beranda', '{"texts":{"headline":"Selamat Datang di Gacharary","subheadline":"Kumpulkan poin, spin, dan koleksi karakter favoritmu."}}', '[]'),
  ('login', '/login', 'active', true, 'Login', '{"texts":{"headline":"Masuk ke Akunmu","subheadline":"Kumpulkan poin, spin, dan koleksi karakter favoritmu.","showSocialLogin":"false"}}', '[{"type":"requiresGuest"}]'),
  ('register', '/register', 'active', true, 'Register', '{"texts":{"headline":"Buat Akun Baru","referralRequired":"false"}}', '[{"type":"requiresGuest"}]'),
  ('dashboard', '/dashboard', 'active', true, 'Dashboard', '{}', '[{"type":"requiresAuth"}]'),
  ('profile', '/profile', 'active', true, 'Profil', '{"texts":{"requireReverify":"true"}}', '[{"type":"requiresAuth"}]'),
  ('prize', '/prize', 'active', true, 'Level & Poin', '{}', '[{"type":"requiresAuth"}]'),
  ('redeem', '/redeem', 'active', true, 'Redeem', '{"texts":{"requirePin":"false"}}', '[{"type":"requiresAuth"}]'),
  ('history', '/history', 'active', true, 'Riwayat', '{}', '[{"type":"requiresAuth"}]'),
  ('camera', '/camera', 'active', true, 'Scan Kamera', '{}', '[{"type":"requiresAuth"},{"type":"requiresFeatureEnabled","params":{"enabled":true}},{"type":"rateLimit","params":{"max":5,"periodHours":24}}]'),
  ('pin', '/pin', 'active', true, 'PIN Keamanan', '{}', '[{"type":"requiresAuth"}]'),
  ('quiz', '/quiz', 'active', true, 'Quiz Berhadiah', '{}', '[{"type":"requiresAuth"},{"type":"requiresFeatureEnabled","params":{"enabled":true}}]'),
  ('spin', '/spin', 'active', true, 'Spin Gacha', '{}', '[{"type":"requiresAuth"},{"type":"requiresFeatureEnabled","params":{"enabled":true}},{"type":"conditionGroup","params":{"operator":"OR","conditions":[{"type":"pinVerified"},{"type":"quizCompleted"},{"type":"cameraScanCompleted"}]}}]'),
  ('point', '/point', 'active', true, 'Poin Saya', '{}', '[{"type":"requiresAuth"}]'),
  ('character', '/character', 'active', true, 'Koleksi Karakter', '{}', '[{"type":"requiresAuth"}]'),
  ('404', '/404', 'active', true, '404 Not Found', '{"texts":{"title":"Halaman Tidak Ditemukan","description":"Halaman yang kamu cari tidak tersedia atau belum dipublikasikan."}}', '[]'),
  ('maintenance', '/maintenance', 'active', true, 'Maintenance', '{"texts":{"maintenanceTitle":"Fitur Sedang Tidak Tersedia","maintenanceMessage":"Halaman ini sedang dinonaktifkan sementara oleh admin."}}', '[]');

-- Levels (§8 no.5).
insert into public.levels (level, exp_required, rewards) values
  (1, 0, 'Akses dasar'),
  (2, 100, 'Badge Bronze + 50 Poin'),
  (3, 300, 'Badge Silver + 100 Poin'),
  (4, 600, 'Badge Gold + 200 Poin'),
  (5, 1000, 'Badge Platinum + Karakter Eksklusif');

-- Point rules (§8 no.12).
insert into public.point_rules (activity, point_awarded) values
  ('Scan barcode/QR', 10),
  ('Selesaikan Quiz harian', 20),
  ('Spin gacha (per hasil Point)', 5),
  ('Referral teman berhasil daftar', 50);

-- Banners (§8 no.3).
insert into public.banners (image_url, href, active, order_index) values
  ('https://placehold.co/800x400?text=Promo+Agustus', '/redeem', true, 1),
  ('https://placehold.co/800x400?text=Event+Spin', '/spin/lokasi-1', true, 2);

-- Characters (§8 no.13).
insert into public.characters (id, name, image_url, rarity, description) values
  ('11111111-1111-1111-1111-111111111111', 'Kucing Api', 'https://placehold.co/300x300?text=Kucing+Api', 'common', 'Karakter pemula yang lincah.'),
  ('22222222-2222-2222-2222-222222222222', 'Naga Es', 'https://placehold.co/300x300?text=Naga+Es', 'rare', 'Karakter langka dengan kekuatan es.'),
  ('33333333-3333-3333-3333-333333333333', 'Phoenix Emas', 'https://placehold.co/300x300?text=Phoenix+Emas', 'legendary', 'Karakter legendaris paling dicari.');

-- Spin location contoh (§8.16) — reward pool + bobot (HANYA terlihat di sini/admin, tidak di publik).
insert into public.spin_locations (slug, name, active, spin_cost, daily_limit, access_rules) values
  ('lokasi-1', 'Mall Central Park', true, 10, 5, '{"operator":"OR","conditions":[{"type":"pinVerified"},{"type":"quizCompleted"},{"type":"cameraScanCompleted"}]}');

insert into public.spin_location_rewards (location_slug, reward_type, label, value, weight, active) values
  ('lokasi-1', 'point', '50 Poin', '50', 50, true),
  ('lokasi-1', 'point', '100 Poin', '100', 20, true),
  ('lokasi-1', 'exp', '20 EXP', '20', 20, true),
  ('lokasi-1', 'character', 'Kucing Api', '11111111-1111-1111-1111-111111111111', 8, true),
  ('lokasi-1', 'character', 'Naga Es', '22222222-2222-2222-2222-222222222222', 2, true),
  ('lokasi-1', 'empty', 'Zonk', null, 30, true);

-- Prizes (§8 no.6, §8.17) — satu tanpa syarat (terbuka semua), satu dengan eligibility.
insert into public.prizes (id, name, description, image_url, point_cost, stock, active) values
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'Voucher Belanja 50rb', 'Voucher belanja senilai Rp50.000', 'https://placehold.co/300x300?text=Voucher+50rb', 100, 50, true),
  ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', 'Merchandise Eksklusif Level 3+', 'Hanya untuk member level 3 ke atas', 'https://placehold.co/300x300?text=Merch+Eksklusif', 300, 10, true);

insert into public.prize_eligibility_rules (prize_id, rule) values
  ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', '{"operator":"AND","conditions":[{"type":"minLevel","params":{"value":3}}]}');

-- Quiz contoh (§8 no.10).
insert into public.quizzes (id, title, point_reward, max_attempts) values
  ('cccccccc-cccc-cccc-cccc-cccccccccccc', 'Quiz Harian: Pengetahuan Umum', 20, 3);

insert into public.quiz_questions (quiz_id, question, choices, correct_choice_id, order_index) values
  ('cccccccc-cccc-cccc-cccc-cccccccccccc', 'Ibu kota Indonesia adalah?',
   '[{"id":"a","label":"Jakarta"},{"id":"b","label":"Bandung"},{"id":"c","label":"Surabaya"}]', 'a', 1),
  ('cccccccc-cccc-cccc-cccc-cccccccccccc', '1 + 1 = ?',
   '[{"id":"a","label":"1"},{"id":"b","label":"2"},{"id":"c","label":"3"}]', 'b', 2);

-- Scan code contoh (§8 no.8).
insert into public.scan_codes (code, point_value, active) values
  ('DEMO-QR-001', 10, true);
