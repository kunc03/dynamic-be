// Supabase Edge Function: create-admin-user
//
// Satu-satunya jalur resmi untuk membuat akun admin/superadmin (§11 dua
// tingkat role). Tidak ada "daftar jadi admin" di halaman publik manapun —
// /register selalu membuat role 'user' (migration 0002_profiles_and_roles.sql,
// kolom role di-revoke dari authenticated). Endpoint ini dijalankan dengan
// SERVICE_ROLE key (Supabase Admin API, auth.admin.createUser) SETELAH
// memverifikasi ulang bahwa pemanggil sudah login DAN role-nya benar-benar
// 'superadmin' di tabel profiles — pengecekan requiredRoles: ['superadmin']
// di frontend saja tidak cukup, endpoint tetap wajib mengotorisasi ulang di
// server (§5.6), karena endpoint ini bisa dipanggil langsung oleh siapapun
// yang tahu URL-nya.
//
// Akun baru dibuat dengan email_confirm: true (skip alur konfirmasi email)
// karena dibuat langsung oleh superadmin yang sudah terverifikasi — beda
// dari signup publik yang tetap perlu verifikasi email pemilik akun sendiri.

import { createClient } from 'jsr:@supabase/supabase-js@2'

const ALLOWED_ROLES = ['admin', 'superadmin']

Deno.serve(async (req) => {
  try {
    const authHeader = req.headers.get('Authorization')
    if (!authHeader) {
      return new Response(JSON.stringify({ error: 'Unauthorized' }), { status: 401 })
    }

    const supabaseUrl = Deno.env.get('SUPABASE_URL')!
    const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!
    const admin = createClient(supabaseUrl, serviceRoleKey)

    // Verifikasi JWT pemanggil (bukan sekadar percaya header/body).
    const jwt = authHeader.replace('Bearer ', '')
    const { data: callerData, error: callerErr } = await admin.auth.getUser(jwt)
    if (callerErr || !callerData?.user) {
      return new Response(JSON.stringify({ error: 'Unauthorized' }), { status: 401 })
    }

    // Wajib superadmin — admin biasa TIDAK boleh menambah admin/superadmin lain.
    const { data: callerProfile } = await admin
      .from('profiles')
      .select('role')
      .eq('id', callerData.user.id)
      .maybeSingle()

    if (callerProfile?.role !== 'superadmin') {
      return new Response(JSON.stringify({ error: 'Hanya superadmin yang bisa menambahkan admin baru' }), { status: 403 })
    }

    const { email, password, name, phone, role } = await req.json()

    if (!email || !password || !name || !role) {
      return new Response(JSON.stringify({ error: 'email, password, name, dan role wajib diisi' }), { status: 400 })
    }
    if (!ALLOWED_ROLES.includes(role)) {
      return new Response(JSON.stringify({ error: `role harus salah satu dari: ${ALLOWED_ROLES.join(', ')}` }), { status: 400 })
    }
    if (String(password).length < 8) {
      return new Response(JSON.stringify({ error: 'Password minimal 8 karakter' }), { status: 400 })
    }

    // Buat akun auth baru, langsung terkonfirmasi (dibuat oleh superadmin).
    const { data: created, error: createErr } = await admin.auth.admin.createUser({
      email,
      password,
      email_confirm: true,
      user_metadata: { name, phone }
    })

    if (createErr || !created?.user) {
      return new Response(JSON.stringify({ error: createErr?.message ?? 'Gagal membuat akun' }), { status: 400 })
    }

    // Trigger on_auth_user_created (migration 0002) otomatis insert row
    // profiles dengan role default 'user' — timpa jadi role yang diminta.
    const { error: roleErr } = await admin
      .from('profiles')
      .update({ role })
      .eq('id', created.user.id)

    if (roleErr) {
      return new Response(JSON.stringify({ error: `Akun dibuat tapi gagal set role: ${roleErr.message}` }), { status: 500 })
    }

    return new Response(JSON.stringify({
      id: created.user.id, email: created.user.email, name, role
    }), { headers: { 'Content-Type': 'application/json' } })
  } catch (err) {
    return new Response(JSON.stringify({ error: (err as Error).message ?? 'Internal error' }), { status: 500 })
  }
})
