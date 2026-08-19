-- Access Gate Engine generik di sisi database (§6.1, reuse §6.3) — versi SQL
-- dari utils/accessGate.ts di frontend. Dipakai RPC redeem_prize dan
-- spin_access_status supaya evaluasi AND/OR/nested group konsisten antara
-- client (untuk UI) dan server (sumber kebenaran, §6.2).
create function public.evaluate_condition_group (p_rule jsonb, p_context jsonb)
returns boolean
language plpgsql
stable
as $$
declare
  v_operator text := coalesce(p_rule ->> 'operator', 'AND');
  v_cond jsonb;
  v_group jsonb;
  v_result boolean;
  v_any boolean := false;
  v_all boolean := true;
  v_has_item boolean := false;
begin
  if p_rule is null then
    return true; -- tanpa rule = terbuka untuk semua (§8.17)
  end if;

  for v_cond in select * from jsonb_array_elements(coalesce(p_rule -> 'conditions', '[]'::jsonb))
  loop
    v_has_item := true;
    case v_cond ->> 'type'
      when 'minLevel' then v_result := coalesce((p_context ->> 'level')::integer, 0) >= coalesce((v_cond -> 'params' ->> 'value')::integer, 0);
      when 'minPointBalance' then v_result := coalesce((p_context ->> 'points')::integer, 0) >= coalesce((v_cond -> 'params' ->> 'value')::integer, 0);
      when 'pinVerified' then v_result := coalesce((p_context ->> 'pinVerified')::boolean, false);
      when 'quizCompleted' then v_result := coalesce((p_context ->> 'quizCompleted')::boolean, false);
      when 'cameraScanCompleted' then v_result := coalesce((p_context ->> 'cameraScanCompleted')::boolean, false);
      else v_result := false;
    end case;
    v_any := v_any or v_result;
    v_all := v_all and v_result;
  end loop;

  for v_group in select * from jsonb_array_elements(coalesce(p_rule -> 'groups', '[]'::jsonb))
  loop
    v_has_item := true;
    v_result := public.evaluate_condition_group(v_group, p_context);
    v_any := v_any or v_result;
    v_all := v_all and v_result;
  end loop;

  if not v_has_item then
    return true;
  end if;

  if v_operator = 'OR' then
    return v_any;
  else
    return v_all;
  end if;
end;
$$;

-- ============================================================================
-- Admin Config Page + Page Builder (§4, §5)
-- ============================================================================

create function public.toggle_page_enabled (p_page_key text, p_enabled boolean)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.is_admin() then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  update public.page_configs set enabled = p_enabled, updated_at = now() where page_key = p_page_key;
  update public.site_settings set config_version = config_version + 1 where id = 1;
end;
$$;

create function public.save_page_config_draft (p_page_key text, p_patch jsonb)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.is_admin() then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  -- Perubahan struktural (blocks/route) dibatasi superadmin (§5.6) — admin
  -- biasa hanya boleh appearance/middleware/schedule lewat Admin Config Page.
  if (p_patch ? 'blocks' or p_patch ? 'route') and not public.is_superadmin() then
    raise exception 'forbidden: structural changes require superadmin' using errcode = '42501';
  end if;

  update public.page_configs set
    draft_title = coalesce(p_patch ->> 'title', draft_title, title),
    draft_appearance = coalesce(p_patch -> 'appearance', draft_appearance, appearance),
    draft_blocks = coalesce(p_patch -> 'blocks', draft_blocks, blocks),
    draft_middlewares = coalesce(p_patch -> 'middlewares', draft_middlewares, middlewares),
    draft_schedule = coalesce(p_patch -> 'schedule', draft_schedule, schedule),
    draft_route = coalesce(p_patch ->> 'route', draft_route, route),
    updated_at = now()
  where page_key = p_page_key;
end;
$$;

create function public.publish_page (p_page_key text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.page_configs%rowtype;
  v_normalized_route text;
  v_conflict_key text;
  v_reserved text[] := array[
    'login', 'register', 'dashboard', 'profile', 'prize', 'redeem', 'history',
    'camera', 'pin', 'quiz', 'spin', 'point', 'character', '404', 'maintenance'
  ];
  v_first_segment text;
begin
  if not public.is_superadmin() then
    raise exception 'forbidden: publish requires superadmin' using errcode = '42501';
  end if;

  select * into v_row from public.page_configs where page_key = p_page_key;
  if not found then
    raise exception 'page not found';
  end if;

  v_normalized_route := lower(regexp_replace(coalesce(v_row.draft_route, v_row.route), '/+$', ''));
  if v_normalized_route = '' then
    v_normalized_route := '/';
  end if;
  v_first_segment := split_part(trim(both '/' from v_normalized_route), '/', 1);

  -- Reserved routes (§5.4): diturunkan dari gabungan slug halaman fitur tetap,
  -- halaman sistem, dan prefix admin/api/preview. Cek ini HANYA berlaku untuk
  -- halaman hasil Page Builder — halaman fitur tetap (login, dashboard, dst.)
  -- justru PEMILIK sah slug tsb dan tetap harus bisa publish appearance/middleware-nya sendiri.
  if v_row.is_page_builder_page and (
    (trim(both '/' from v_normalized_route) = any (v_reserved)) or v_first_segment in ('admin', 'api', 'preview')
  ) then
    raise exception 'route_conflict: "%" adalah reserved route', v_normalized_route using errcode = 'P0001';
  end if;

  select page_key into v_conflict_key
  from public.page_configs
  where status = 'active'
    and page_key <> p_page_key
    and lower(regexp_replace(route, '/+$', '')) = v_normalized_route
  limit 1;

  if v_conflict_key is not null then
    raise exception 'route_conflict: route sudah dipakai halaman "%"', v_conflict_key using errcode = 'P0001';
  end if;

  -- Snapshot versi SEBELUM ditimpa (§4.3 versioning dasar untuk rollback).
  insert into public.page_config_versions (page_key, version, snapshot)
  values (p_page_key, v_row.published_version, to_jsonb(v_row));

  update public.page_configs set
    title = coalesce(v_row.draft_title, v_row.title),
    route = coalesce(v_row.draft_route, v_row.route),
    appearance = coalesce(v_row.draft_appearance, v_row.appearance),
    blocks = coalesce(v_row.draft_blocks, v_row.blocks),
    middlewares = coalesce(v_row.draft_middlewares, v_row.middlewares),
    schedule = coalesce(v_row.draft_schedule, v_row.schedule),
    status = 'active',
    published_version = v_row.published_version + 1,
    draft_title = null, draft_appearance = null, draft_blocks = null,
    draft_middlewares = null, draft_schedule = null, draft_route = null,
    updated_at = now()
  where page_key = p_page_key;

  update public.site_settings set config_version = config_version + 1 where id = 1;
end;
$$;

create function public.rollback_page (p_page_key text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_snapshot jsonb;
begin
  if not public.is_superadmin() then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  select snapshot into v_snapshot from public.page_config_versions
  where page_key = p_page_key order by version desc limit 1;

  if v_snapshot is null then
    raise exception 'tidak ada versi sebelumnya untuk di-rollback';
  end if;

  update public.page_configs set
    title = v_snapshot ->> 'title',
    route = v_snapshot ->> 'route',
    status = v_snapshot ->> 'status',
    enabled = (v_snapshot ->> 'enabled')::boolean,
    appearance = v_snapshot -> 'appearance',
    blocks = v_snapshot -> 'blocks',
    middlewares = v_snapshot -> 'middlewares',
    schedule = v_snapshot -> 'schedule',
    published_version = (v_snapshot ->> 'published_version')::integer,
    updated_at = now()
  where page_key = p_page_key;

  update public.site_settings set config_version = config_version + 1 where id = 1;
end;
$$;

create function public.create_page (p_title text, p_route text)
returns table (page_key text)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_key text;
begin
  if not public.is_superadmin() then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  v_key := 'page-' || substr(md5(random()::text || clock_timestamp()::text), 1, 10);

  insert into public.page_configs (page_key, route, status, enabled, title, is_page_builder_page, blocks)
  values (
    v_key, p_route, 'draft', true, p_title, true,
    jsonb_build_array(jsonb_build_object('id', 'blk_header', 'type', 'Header', 'enabled', true, 'props', jsonb_build_object('title', p_title)))
  );

  return query select v_key;
end;
$$;

-- Duplikasi halaman (§5.4): ID tiap blok di-generate ulang secara atomik di
-- server supaya halaman hasil duplikat independen dari sumbernya.
create function public.duplicate_page (p_page_key text)
returns table (page_key text)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_source public.page_configs%rowtype;
  v_new_key text;
  v_new_blocks jsonb := '[]'::jsonb;
  v_block jsonb;
begin
  if not public.is_superadmin() then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  select * into v_source from public.page_configs where page_configs.page_key = p_page_key;
  if not found then
    raise exception 'page not found';
  end if;

  v_new_key := 'page-' || substr(md5(random()::text || clock_timestamp()::text), 1, 10);

  for v_block in select * from jsonb_array_elements(v_source.blocks)
  loop
    v_new_blocks := v_new_blocks || jsonb_build_array(
      v_block || jsonb_build_object('id', 'blk_' || substr(md5(random()::text || clock_timestamp()::text), 1, 10))
    );
  end loop;

  insert into public.page_configs (page_key, route, status, enabled, title, appearance, blocks, middlewares, schedule, limits, is_page_builder_page)
  values (
    v_new_key, v_source.route || '-copy', 'draft', v_source.enabled, v_source.title || ' (Copy)',
    v_source.appearance, v_new_blocks, v_source.middlewares, v_source.schedule, v_source.limits, true
  );

  return query select v_new_key;
end;
$$;

-- ============================================================================
-- Kelola Lokasi Spin (§8.16)
-- ============================================================================

create function public.upsert_spin_location (p_slug text, p_name text, p_active boolean, p_rewards jsonb)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_total_weight integer;
begin
  if not public.is_admin() then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  select coalesce(sum((r ->> 'weight')::integer), 0) into v_total_weight from jsonb_array_elements(p_rewards) r;
  if v_total_weight <= 0 then
    raise exception 'total bobot pool tidak boleh nol — tambah minimal satu item aktif (§8.16)';
  end if;

  insert into public.spin_locations (slug, name, active)
  values (p_slug, p_name, p_active)
  on conflict (slug) do update set name = excluded.name, active = excluded.active;

  delete from public.spin_location_rewards where location_slug = p_slug;

  insert into public.spin_location_rewards (location_slug, reward_type, label, value, weight, active)
  select p_slug, r ->> 'type', r ->> 'label', r ->> 'value', coalesce((r ->> 'weight')::integer, 1), true
  from jsonb_array_elements(p_rewards) r;
end;
$$;

create function public.duplicate_spin_location (p_slug text)
returns table (slug text)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_source public.spin_locations%rowtype;
  v_new_slug text;
begin
  if not public.is_admin() then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  select * into v_source from public.spin_locations where spin_locations.slug = p_slug;
  if not found then
    raise exception 'location not found';
  end if;

  v_new_slug := p_slug || '-copy-' || substr(md5(random()::text), 1, 4);

  insert into public.spin_locations (slug, name, active, spin_cost, daily_limit, access_rules)
  values (v_new_slug, v_source.name || ' (Copy)', false, v_source.spin_cost, v_source.daily_limit, v_source.access_rules);

  insert into public.spin_location_rewards (location_slug, reward_type, label, value, weight, active)
  select v_new_slug, reward_type, label, value, weight, active from public.spin_location_rewards where location_slug = p_slug;

  return query select v_new_slug;
end;
$$;

create function public.spin_access_status (p_location_slug text)
returns jsonb
language plpgsql
security definer
stable
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_rules jsonb;
  v_profile public.profiles%rowtype;
  v_context jsonb;
  v_details jsonb := '[]'::jsonb;
  v_cond jsonb;
  v_leaf boolean;
begin
  select access_rules into v_rules from public.spin_locations where slug = p_location_slug;
  if v_rules is null then
    return jsonb_build_object('passed', false, 'details', '[]'::jsonb);
  end if;

  select * into v_profile from public.profiles where id = v_user_id;

  v_context := jsonb_build_object(
    'level', coalesce(v_profile.level, 1),
    'points', coalesce(v_profile.point_balance, 0),
    'pinVerified', v_profile.pin_verified_at is not null and v_profile.pin_verified_at > now() - interval '1 day',
    'quizCompleted', exists(select 1 from public.quiz_attempts where user_id = v_user_id and created_at >= date_trunc('day', now())),
    'cameraScanCompleted', exists(select 1 from public.scan_logs where user_id = v_user_id and created_at >= date_trunc('day', now()))
  );

  for v_cond in select * from jsonb_array_elements(coalesce(v_rules -> 'conditions', '[]'::jsonb))
  loop
    v_leaf := case v_cond ->> 'type'
      when 'pinVerified' then (v_context ->> 'pinVerified')::boolean
      when 'quizCompleted' then (v_context ->> 'quizCompleted')::boolean
      when 'cameraScanCompleted' then (v_context ->> 'cameraScanCompleted')::boolean
      else false
    end;
    v_details := v_details || jsonb_build_array(jsonb_build_object('type', v_cond ->> 'type', 'passed', v_leaf));
  end loop;

  return jsonb_build_object('passed', public.evaluate_condition_group(v_rules, v_context), 'details', v_details);
end;
$$;

-- ============================================================================
-- Kelola Katalog Hadiah + Redeem (§8.17, §8 no.6, §6.3)
-- ============================================================================

create function public.upsert_prize (p_id uuid, p_name text, p_point_cost integer, p_stock integer, p_active boolean, p_eligibility jsonb)
returns table (id uuid)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_id uuid;
begin
  if not public.is_admin() then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  if p_id is null then
    insert into public.prizes (name, point_cost, stock, active) values (p_name, p_point_cost, p_stock, p_active)
    returning prizes.id into v_id;
  else
    update public.prizes set name = p_name, point_cost = p_point_cost, stock = p_stock, active = p_active where prizes.id = p_id;
    v_id := p_id;
  end if;

  delete from public.prize_eligibility_rules where prize_id = v_id;
  if p_eligibility is not null then
    insert into public.prize_eligibility_rules (prize_id, rule) values (v_id, p_eligibility);
  end if;

  return query select v_id;
end;
$$;

create function public.redeem_prize (p_prize_id uuid, p_shipping_info jsonb)
returns table (redemption_id uuid)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_prize public.prizes%rowtype;
  v_profile public.profiles%rowtype;
  v_rule jsonb;
  v_new_redemption_id uuid;
  v_requires_pin boolean;
  v_pin_ok boolean;
begin
  if v_user_id is null then
    raise exception 'unauthenticated' using errcode = '28000';
  end if;

  select * into v_profile from public.profiles where id = v_user_id for update;
  select * into v_prize from public.prizes where id = p_prize_id for update;

  if not found or not v_prize.active then
    raise exception 'hadiah tidak ditemukan atau tidak aktif';
  end if;
  if v_prize.stock <= 0 then
    raise exception 'stok habis';
  end if;
  if v_profile.point_balance < v_prize.point_cost then
    raise exception 'poin tidak mencukupi';
  end if;

  v_pin_ok := v_profile.pin_verified_at is not null and v_profile.pin_verified_at > now() - interval '10 minutes';

  select rule into v_rule from public.prize_eligibility_rules where prize_id = p_prize_id;
  if not public.evaluate_condition_group(v_rule, jsonb_build_object(
    'level', v_profile.level, 'points', v_profile.point_balance, 'pinVerified', v_pin_ok
  )) then
    raise exception 'tidak memenuhi syarat kelayakan hadiah ini';
  end if;

  select exists(
    select 1 from jsonb_array_elements(coalesce((select middlewares from public.page_configs where page_key = 'redeem'), '[]'::jsonb)) m
    where m ->> 'type' = 'requiresPinVerified'
  ) into v_requires_pin;

  if v_requires_pin and not v_pin_ok then
    raise exception 'requires_pin_verification';
  end if;

  update public.prizes set stock = stock - 1 where id = p_prize_id;
  update public.profiles set point_balance = point_balance - v_prize.point_cost, updated_at = now() where id = v_user_id;

  insert into public.redemptions (user_id, prize_id, point_spent, shipping_info)
  values (v_user_id, p_prize_id, v_prize.point_cost, p_shipping_info)
  returning redemptions.id into v_new_redemption_id;

  insert into public.history (user_id, type, description, amount)
  values (v_user_id, 'redeem', 'Redeem: ' || v_prize.name, -v_prize.point_cost);

  return query select v_new_redemption_id;
end;
$$;

-- ============================================================================
-- Quiz (§8 no.10)
-- ============================================================================

create function public.submit_quiz (p_quiz_id uuid, p_answers jsonb)
returns table (score integer, point_awarded integer)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_quiz public.quizzes%rowtype;
  v_attempt_count integer;
  v_question record;
  v_correct integer := 0;
  v_total integer := 0;
  v_score integer;
  v_awarded integer := 0;
begin
  if v_user_id is null then
    raise exception 'unauthenticated' using errcode = '28000';
  end if;

  select * into v_quiz from public.quizzes where id = p_quiz_id;
  if not found then
    raise exception 'quiz not found';
  end if;
  if now() < v_quiz.start_date or now() > v_quiz.end_date then
    raise exception 'quiz tidak dalam periode aktif';
  end if;

  select count(*) into v_attempt_count from public.quiz_attempts where quiz_id = p_quiz_id and user_id = v_user_id;
  if v_attempt_count >= v_quiz.max_attempts then
    raise exception 'sudah mencapai batas percobaan quiz ini';
  end if;

  for v_question in select * from public.quiz_questions where quiz_id = p_quiz_id
  loop
    v_total := v_total + 1;
    if p_answers ->> v_question.id::text = v_question.correct_choice_id then
      v_correct := v_correct + 1;
    end if;
  end loop;

  v_score := case when v_total > 0 then round((v_correct::numeric / v_total) * 100) else 0 end;
  if v_total > 0 and v_correct = v_total then
    v_awarded := v_quiz.point_reward;
  end if;

  insert into public.quiz_attempts (quiz_id, user_id, score, point_awarded, answers)
  values (p_quiz_id, v_user_id, v_score, v_awarded, p_answers);

  if v_awarded > 0 then
    update public.profiles set point_balance = point_balance + v_awarded, updated_at = now() where id = v_user_id;
    insert into public.history (user_id, type, description, amount)
    values (v_user_id, 'quiz', 'Quiz: ' || v_quiz.title, v_awarded);
  end if;

  return query select v_score, v_awarded;
end;
$$;

-- ============================================================================
-- PIN (§8 no.9)
-- ============================================================================

create function public.set_pin (p_pin text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
begin
  if v_user_id is null then
    raise exception 'unauthenticated' using errcode = '28000';
  end if;
  if length(p_pin) < 6 then
    raise exception 'PIN minimal 6 digit';
  end if;
  update public.profiles set pin_hash = crypt(p_pin, gen_salt('bf')), pin_verified_at = now() where id = v_user_id;
end;
$$;

create function public.verify_pin (p_pin text)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_hash text;
  v_ok boolean;
begin
  if v_user_id is null then
    raise exception 'unauthenticated' using errcode = '28000';
  end if;
  select pin_hash into v_hash from public.profiles where id = v_user_id;
  if v_hash is null then
    raise exception 'pin belum diset';
  end if;
  v_ok := (v_hash = crypt(p_pin, v_hash));
  if v_ok then
    update public.profiles set pin_verified_at = now() where id = v_user_id;
  end if;
  return v_ok;
end;
$$;

create function public.pin_status ()
returns table (is_set boolean)
language sql
security definer
stable
set search_path = public
as $$
  select (pin_hash is not null) from public.profiles where id = auth.uid();
$$;

-- ============================================================================
-- Camera scan (§8 no.8) + condition_status generik (§6 tabel condition)
-- ============================================================================

create function public.verify_scan (p_code text)
returns table (message text, point_awarded integer)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_scan public.scan_codes%rowtype;
  v_today_count integer;
  v_daily_limit integer := 5; -- TODO(§4.2 limits): baca dari page_configs.limits pageKey='camera'
begin
  if v_user_id is null then
    raise exception 'unauthenticated' using errcode = '28000';
  end if;

  select * into v_scan from public.scan_codes where code = p_code and active = true;
  if not found then
    return query select 'Kode tidak valid'::text, 0;
    return;
  end if;

  select count(*) into v_today_count from public.scan_logs where user_id = v_user_id and created_at >= date_trunc('day', now());
  if v_today_count >= v_daily_limit then
    return query select 'Kuota scan hari ini sudah habis'::text, 0;
    return;
  end if;

  insert into public.scan_logs (user_id, code, point_awarded) values (v_user_id, p_code, v_scan.point_value);
  update public.profiles set point_balance = point_balance + v_scan.point_value, updated_at = now() where id = v_user_id;
  insert into public.history (user_id, type, description, amount) values (v_user_id, 'point_in', 'Scan: ' || p_code, v_scan.point_value);

  return query select 'Berhasil, poin ditambahkan'::text, v_scan.point_value;
end;
$$;

create function public.condition_status (p_types text[])
returns jsonb
language plpgsql
security definer
stable
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_result jsonb := '{}'::jsonb;
begin
  if v_user_id is null then
    return '{}'::jsonb;
  end if;

  if 'quizCompleted' = any (p_types) then
    v_result := v_result || jsonb_build_object('quizCompleted', exists(
      select 1 from public.quiz_attempts where user_id = v_user_id and created_at >= date_trunc('day', now())
    ));
  end if;

  if 'cameraScanCompleted' = any (p_types) then
    v_result := v_result || jsonb_build_object('cameraScanCompleted', exists(
      select 1 from public.scan_logs where user_id = v_user_id and created_at >= date_trunc('day', now())
    ));
  end if;

  return v_result;
end;
$$;

-- ============================================================================
-- Point summary (§8 no.12)
-- ============================================================================

create function public.point_summary (p_user_id uuid)
returns jsonb
language plpgsql
security definer
stable
set search_path = public
as $$
declare
  v_breakdown jsonb;
begin
  if p_user_id <> auth.uid() and not public.is_admin() then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  select coalesce(jsonb_agg(jsonb_build_object('source', type, 'total', total)), '[]'::jsonb) into v_breakdown
  from (
    select type, sum(amount) as total from public.history
    where user_id = p_user_id and amount > 0
    group by type
  ) t;

  return jsonb_build_object('breakdown', v_breakdown, 'expiry_info', null);
end;
$$;

-- ============================================================================
-- Grants: fungsi RPC di atas dipanggil client lewat supabase.rpc(...) sebagai
-- role authenticated. Otorisasi per-role sudah dicek di dalam tiap fungsi
-- (is_admin()/is_superadmin()) — grant di sini cuma soal siapa yang boleh
-- MEMANGGIL, bukan bypass pengecekan role.
-- ============================================================================
grant execute on function
  public.toggle_page_enabled, public.save_page_config_draft, public.publish_page, public.rollback_page,
  public.create_page, public.duplicate_page, public.upsert_spin_location, public.duplicate_spin_location,
  public.spin_access_status, public.upsert_prize, public.redeem_prize, public.submit_quiz,
  public.set_pin, public.verify_pin, public.pin_status, public.verify_scan, public.condition_status,
  public.point_summary
to authenticated;
