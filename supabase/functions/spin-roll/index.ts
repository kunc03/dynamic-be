// Supabase Edge Function: spin-roll (§6.2, §8 no.11)
//
// Weighted random reward selection SELALU dijalankan di server. Kalau logika
// roll dihitung di browser, angka acak dan hasilnya bisa dibaca/dimanipulasi
// lewat devtools sebelum dikirim ke server — jadi client hanya mengirim
// "spin di lokasi X" dan menerima hasil jadi, tidak pernah melihat/memengaruhi
// proses pengacakan (§6.2).
//
// Dijalankan dengan SERVICE_ROLE key (bypass RLS) SETELAH memverifikasi JWT
// user yang mengirim request — supaya bisa membaca bobot asli reward pool
// (§8.16 catatan keamanan: bobot tidak pernah diekspos ke tabel yang bisa
// dibaca publik) dan menulis ke tabel yang di-lock "no_direct_write" oleh RLS.

import { createClient } from 'jsr:@supabase/supabase-js@2'

interface RewardRow {
  id: string
  reward_type: 'character' | 'point' | 'exp' | 'empty'
  label: string
  value: string | null
  weight: number
}

interface ConditionRef { type: string, params?: Record<string, unknown> }
interface ConditionGroup { operator: 'AND' | 'OR', conditions: ConditionRef[], groups?: ConditionGroup[] }

function evaluateConditionGroup (group: ConditionGroup | null, ctx: Record<string, unknown>): boolean {
  if (!group) return true
  const results: boolean[] = []

  for (const c of group.conditions ?? []) {
    switch (c.type) {
      case 'pinVerified':
        results.push(!!ctx.pinVerified)
        break
      case 'quizCompleted':
        results.push(!!ctx.quizCompleted)
        break
      case 'cameraScanCompleted':
        results.push(!!ctx.cameraScanCompleted)
        break
      default:
        results.push(false)
    }
  }
  for (const g of group.groups ?? []) {
    results.push(evaluateConditionGroup(g, ctx))
  }
  if (!results.length) return true
  return group.operator === 'OR' ? results.some(Boolean) : results.every(Boolean)
}

/** Weighted random selection (§6.2): akumulasikan bobot, tarik angka acak, telusuri titik jatuhnya. */
function weightedPick (rewards: RewardRow[]): RewardRow {
  const totalWeight = rewards.reduce((sum, r) => sum + r.weight, 0)
  let roll = Math.random() * totalWeight
  for (const reward of rewards) {
    roll -= reward.weight
    if (roll <= 0) return reward
  }
  return rewards[rewards.length - 1]
}

Deno.serve(async (req) => {
  try {
    const authHeader = req.headers.get('Authorization')
    if (!authHeader) {
      return new Response(JSON.stringify({ error: 'Unauthorized' }), { status: 401 })
    }

    const supabaseUrl = Deno.env.get('SUPABASE_URL')!
    const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!
    const admin = createClient(supabaseUrl, serviceRoleKey)

    // Verifikasi JWT user yang mengirim request (bukan sekadar percaya body).
    const jwt = authHeader.replace('Bearer ', '')
    const { data: userData, error: userErr } = await admin.auth.getUser(jwt)
    if (userErr || !userData?.user) {
      return new Response(JSON.stringify({ error: 'Unauthorized' }), { status: 401 })
    }
    const userId = userData.user.id

    const { locationSlug } = await req.json()
    if (!locationSlug) {
      return new Response(JSON.stringify({ error: 'locationSlug wajib diisi' }), { status: 400 })
    }

    const { data: location } = await admin
      .from('spin_locations')
      .select('slug, name, active, spin_cost, daily_limit, access_rules')
      .eq('slug', locationSlug)
      .maybeSingle()

    if (!location || !location.active) {
      return new Response(JSON.stringify({ error: 'Lokasi spin tidak ditemukan / tidak aktif' }), { status: 404 })
    }

    const { data: profile } = await admin
      .from('profiles')
      .select('point_balance, level, exp, next_level_exp, pin_verified_at')
      .eq('id', userId)
      .single()

    if (!profile) {
      return new Response(JSON.stringify({ error: 'Profil tidak ditemukan' }), { status: 404 })
    }

    // rateLimit (§6 tabel): batas spin per hari per lokasi.
    const startOfDay = new Date(); startOfDay.setUTCHours(0, 0, 0, 0)
    const { count: todayCount } = await admin
      .from('spin_rolls')
      .select('id', { count: 'exact', head: true })
      .eq('user_id', userId)
      .eq('location_slug', locationSlug)
      .gte('created_at', startOfDay.toISOString())

    if ((todayCount ?? 0) >= location.daily_limit) {
      return new Response(JSON.stringify({ error: 'Batas spin harian di lokasi ini sudah tercapai' }), { status: 429 })
    }

    // conditionGroup gate (§6.1) — evaluasi ulang di server, jangan percaya status dari client.
    const pinVerified = !!profile.pin_verified_at && (Date.now() - new Date(profile.pin_verified_at).getTime()) < 24 * 60 * 60 * 1000
    const { data: quizToday } = await admin
      .from('quiz_attempts').select('id', { count: 'exact', head: true })
      .eq('user_id', userId).gte('created_at', startOfDay.toISOString())
    const { data: scanToday } = await admin
      .from('scan_logs').select('id', { count: 'exact', head: true })
      .eq('user_id', userId).gte('created_at', startOfDay.toISOString())

    const gatePassed = evaluateConditionGroup(location.access_rules as ConditionGroup, {
      pinVerified,
      quizCompleted: !!quizToday,
      cameraScanCompleted: !!scanToday
    })
    if (!gatePassed) {
      return new Response(JSON.stringify({ error: 'Syarat akses (PIN/Quiz/Camera) belum terpenuhi' }), { status: 403 })
    }

    // requiresPointBalance (§6 tabel) — biaya spin (poin/tiket).
    if (profile.point_balance < location.spin_cost) {
      return new Response(JSON.stringify({ error: 'Poin/tiket tidak mencukupi' }), { status: 402 })
    }

    const { data: rewards } = await admin
      .from('spin_location_rewards')
      .select('id, reward_type, label, value, weight')
      .eq('location_slug', locationSlug)
      .eq('active', true)

    if (!rewards?.length) {
      return new Response(JSON.stringify({ error: 'Reward pool lokasi ini kosong' }), { status: 500 })
    }

    const picked = weightedPick(rewards as RewardRow[])

    // Terapkan hasil: kurangi poin/tiket, tambah Point/EXP/koleksi karakter sesuai hasil.
    let pointDelta = -location.spin_cost
    let expDelta = 0

    if (picked.reward_type === 'point') {
      pointDelta += Number(picked.value ?? 0)
    } else if (picked.reward_type === 'exp') {
      expDelta = Number(picked.value ?? 0)
    } else if (picked.reward_type === 'character' && picked.value) {
      await admin.from('user_characters').upsert({ user_id: userId, character_id: picked.value }, { onConflict: 'user_id,character_id' })
    }

    let newLevel = profile.level
    let newExp = profile.exp + expDelta
    let newNextLevelExp = profile.next_level_exp
    if (expDelta > 0) {
      const { data: levels } = await admin.from('levels').select('level, exp_required').order('level')
      for (const lvl of levels ?? []) {
        if (newExp >= lvl.exp_required && lvl.level > newLevel) {
          newLevel = lvl.level
        }
      }
      const nextLevelRow = (levels ?? []).find(l => l.level === newLevel + 1)
      newNextLevelExp = nextLevelRow?.exp_required ?? newNextLevelExp
    }

    await admin.from('profiles').update({
      point_balance: profile.point_balance + pointDelta,
      exp: newExp,
      level: newLevel,
      next_level_exp: newNextLevelExp,
      updated_at: new Date().toISOString()
    }).eq('id', userId)

    await admin.from('spin_rolls').insert({
      user_id: userId, location_slug: locationSlug, reward_id: picked.id,
      reward_type: picked.reward_type, reward_label: picked.label
    })

    await admin.from('history').insert({
      user_id: userId, type: 'spin', description: `Spin di ${location.name}: ${picked.label}`, amount: pointDelta
    })

    return new Response(JSON.stringify({ type: picked.reward_type, label: picked.label }), {
      headers: { 'Content-Type': 'application/json' }
    })
  } catch (err) {
    return new Response(JSON.stringify({ error: (err as Error).message ?? 'Internal error' }), { status: 500 })
  }
})
