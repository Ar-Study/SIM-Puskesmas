import { supabase } from './supabase';

export async function signIn(email, password) {
  const { data, error } = await supabase.auth.signInWithPassword({ email, password });
  if (error) throw error;
  return data;
}

export async function signOut() {
  const { error } = await supabase.auth.signOut();
  if (error) throw error;
}

export async function getCurrentUser() {
  try {
    const { data: { user }, error: authError } = await supabase.auth.getUser();
    if (authError || !user) return null;

    let profile = null;
    try {
      const { data } = await supabase
        .from('profiles')
        .select('*, puskesmas(*)')
        .eq('id', user.id)
        .single();
      profile = data;
    } catch (e) {
      console.warn('Profile fetch failed (table may not exist):', e.message);
    }

    if (!profile) {
      const fallback = {
        id: user.id,
        full_name: user.email?.split('@')[0] || 'User',
        email: user.email,
        role: 'admin',
        puskesmas_id: 'PKM-DEFAULT',
        employee_id: null,
        is_active: true,
        profilePersisted: false
      };

      // Try to persist the profile in the database
      const { data: upserted, error: upsertErr } = await supabase
        .from('profiles')
        .upsert({
          id: fallback.id,
          full_name: fallback.full_name,
          email: fallback.email,
          role: fallback.role,
          puskesmas_id: fallback.puskesmas_id,
          is_active: true
        }, { onConflict: 'id' })
        .select('*, puskesmas(*)')
        .single();

      if (upsertErr) {
        console.warn('Profile upsert failed (RLS may block INSERT on profiles):', upsertErr.message);
      } else {
        fallback.profilePersisted = true;
        Object.assign(fallback, upserted);
      }

      profile = fallback;
    } else {
      // Profile found in DB - it's persisted
      profile.profilePersisted = true;
    }

    return { ...user, profile };
  } catch (e) {
    console.error('getCurrentUser error:', e);
    return null;
  }
}

export async function getProfile(userId) {
  const { data, error } = await supabase
    .from('profiles')
    .select('*')
    .eq('id', userId)
    .single();
  if (error) throw error;
  return data;
}

export async function logAudit(action, tableName, recordId = null, oldData = null, newData = null) {
  try {
    const { data: { user } } = await supabase.auth.getUser();
    if (!user) return;

    await supabase.from('audit_logs').insert({
      user_id: user.id,
      action,
      table_name: tableName,
      record_id: recordId,
      old_data: oldData,
      new_data: newData
    });
  } catch (e) {
    console.warn('Audit log failed:', e.message);
  }
}

export function isSuperAdmin(profile) {
  return profile?.role === 'super_admin';
}

export function isAdmin(profile) {
  return profile?.role === 'super_admin' || profile?.role === 'admin';
}

export async function createTenantUser({ email, password, full_name, role, puskesmas_id = null, phone = null }) {
  const { data, error } = await supabase.rpc('admin_create_user', {
    p_email: email,
    p_password: password,
    p_full_name: full_name,
    p_role: role,
    p_puskesmas_id: puskesmas_id || null,
    p_phone: phone || null
  });
  if (error) throw error;
  return data;
}

export async function updateTenantUser({ user_id, full_name, role, puskesmas_id = null, phone = null, is_active = true }) {
  const { error } = await supabase.rpc('admin_update_user', {
    p_user_id: user_id,
    p_full_name: full_name,
    p_role: role,
    p_puskesmas_id: puskesmas_id || null,
    p_phone: phone || null,
    p_is_active: is_active
  });
  if (error) throw error;
}

export async function seedDefaultPuskesmasClinics(puskesmas_id) {
  const { error } = await supabase.rpc('seed_default_puskesmas_clinics', {
    p_puskesmas_id: puskesmas_id
  });
  if (error) throw error;
}

export async function seedDefaultPuskesmasTariffs(puskesmas_id) {
  const { error } = await supabase.rpc('seed_default_puskesmas_tariffs', {
    p_puskesmas_id: puskesmas_id
  });
  if (error) throw error;
}

export const ROLE_ALLOWED_PATHS = {
  super_admin: ['/', '/apm', '/registrasi', '/igd', '/rawat-jalan', '/rekam-medis', '/rawat-inap', '/laboratorium', '/radiologi', '/farmasi', '/kasir', '/laporan', '/admin'],
  admin: ['/', '/apm', '/registrasi', '/igd', '/rawat-jalan', '/rekam-medis', '/rawat-inap', '/laboratorium', '/radiologi', '/farmasi', '/kasir', '/laporan', '/admin'],
  registrasi: ['/', '/apm', '/registrasi', '/igd', '/rawat-inap', '/rekam-medis'],
  dokter: ['/', '/igd', '/rawat-jalan', '/rekam-medis', '/rawat-inap', '/radiologi', '/laporan'],
  perawat: ['/', '/igd', '/rawat-jalan', '/rekam-medis', '/rawat-inap'],
  bidan: ['/', '/igd', '/rawat-jalan', '/rekam-medis', '/rawat-inap'],
  apoteker: ['/', '/farmasi', '/laporan'],
  lab_teknis: ['/', '/laboratorium', '/radiologi', '/laporan'],
  radiologi: ['/', '/radiologi', '/laporan'],
  kasir: ['/', '/kasir', '/laporan']
};

export function canAccessPath(role, path) {
  if (!role) return path === '/';
  if (role === 'super_admin' || role === 'admin') return true;
  const allowed = ROLE_ALLOWED_PATHS[role] || ['/'];
  if (path === '/') return allowed.includes('/');
  return allowed.some((p) => p !== '/' && (path === p || path.startsWith(p + '/')));
}

export function hasPermission(profile, permission) {
  if (!profile) return false;
  if (profile.role === 'super_admin' || profile.role === 'admin') return true;
  const perms = {
    registrasi: ['patients', 'visitations', 'queue_numbers', 'online_registrations'],
    dokter: ['cppt', 'diagnoses', 'prescriptions', 'lab_orders', 'tariffs', 'treatment_bills', 'assessments'],
    perawat: ['assessments', 'cppt'],
    apoteker: ['prescriptions_dispense', 'drugs', 'drug_stock_logs'],
    lab_teknis: ['lab_orders', 'lab_analysis'],
    kasir: ['billing_invoices', 'treatment_bills'],
    bidan: ['cppt', 'assessments', 'prescriptions']
  };
  return perms[profile.role]?.includes(permission) ?? false;
}
