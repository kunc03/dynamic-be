-- Quiz (§8 no.10) — CRUD pertanyaan admin, attempt & penilaian di server.
create table public.quizzes (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  point_reward integer not null default 0,
  max_attempts integer not null default 1,
  start_date timestamptz not null default now(),
  end_date timestamptz not null default (now() + interval '100 years')
);

create table public.quiz_questions (
  id uuid primary key default gen_random_uuid(),
  quiz_id uuid not null references public.quizzes (id) on delete cascade,
  question text not null,
  -- choices: [{ id, label }], correct_choice_id TIDAK diekspos lewat select biasa (lihat RLS di bawah).
  choices jsonb not null default '[]'::jsonb,
  correct_choice_id text not null,
  order_index integer not null default 0
);

create table public.quiz_attempts (
  id uuid primary key default gen_random_uuid(),
  quiz_id uuid not null references public.quizzes (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  score integer not null default 0,
  point_awarded integer not null default 0,
  answers jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

alter table public.quizzes enable row level security;
alter table public.quiz_questions enable row level security;
alter table public.quiz_attempts enable row level security;

create policy "quizzes_select_all" on public.quizzes for select using (true);
create policy "quizzes_write_admin" on public.quizzes for all using (public.is_admin()) with check (public.is_admin());

-- Pertanyaan boleh dibaca publik TAPI tanpa correct_choice_id — dibatasi lewat
-- view (di bawah), bukan select langsung ke tabel untuk role authenticated biasa.
create policy "quiz_questions_select_admin_only"
  on public.quiz_questions for select
  using (public.is_admin());
create policy "quiz_questions_write_admin"
  on public.quiz_questions for all
  using (public.is_admin()) with check (public.is_admin());

-- View publik tanpa correct_choice_id (dipakai quizStore.fetchQuestions, §8 no.10).
-- SENGAJA TIDAK security_invoker: view berjalan sebagai owner (bypass RLS
-- "admin only" pada tabel dasarnya) supaya user biasa tetap bisa baca
-- pertanyaan tanpa correct_choice_id — kalau security_invoker=true, RLS tabel
-- dasar akan tetap memblokir user biasa dan view ini jadi selalu kosong.
create view public.quiz_questions_public
  as select id, quiz_id, question, choices, order_index from public.quiz_questions;

grant select on public.quiz_questions_public to authenticated;

create policy "quiz_attempts_select_own" on public.quiz_attempts for select using (auth.uid() = user_id or public.is_admin());
create policy "quiz_attempts_no_direct_write" on public.quiz_attempts for all using (false) with check (false);
