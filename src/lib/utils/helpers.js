export function formatDate(date) {
  if (!date) return '-';
  return new Date(date).toLocaleDateString('id-ID', { day: '2-digit', month: 'short', year: 'numeric' });
}

export function formatDateTime(date) {
  if (!date) return '-';
  return new Date(date).toLocaleDateString('id-ID', {
    day: '2-digit', month: 'short', year: 'numeric',
    hour: '2-digit', minute: '2-digit'
  });
}

export function formatCurrency(amount) {
  return new Intl.NumberFormat('id-ID', { style: 'currency', currency: 'IDR', minimumFractionDigits: 0 }).format(amount || 0);
}

export function generateId(prefix = '') {
  const now = new Date();
  const ts = now.getFullYear().toString().slice(-2) +
    String(now.getMonth() + 1).padStart(2, '0') +
    String(now.getDate()).padStart(2, '0') +
    String(now.getHours()).padStart(2, '0') +
    String(now.getMinutes()).padStart(2, '0') +
    String(now.getSeconds()).padStart(2, '0');
  const rand = Math.random().toString(36).substring(2, 6).toUpperCase();
  return prefix ? `${prefix}-${ts}-${rand}` : `${ts}-${rand}`;
}

export function generateNoRegistration(seq) {
  const d = new Date();
  const y = d.getFullYear().toString().slice(-2);
  const m = String(d.getMonth() + 1).padStart(2, '0');
  return `REG${y}${m}${String(seq).padStart(5, '0')}`;
}

export function generateVisitId() {
  const d = new Date();
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, '0');
  const day = String(d.getDate()).padStart(2, '0');
  const rand = Math.random().toString(36).substring(2, 8).toUpperCase();
  return `VIS${y}${m}${day}${rand}`;
}

export function generateQueueNumber(seq, prefix = 'A') {
  const d = new Date();
  const y = d.getFullYear().toString().slice(-2);
  const m = String(d.getMonth() + 1).padStart(2, '0');
  const day = String(d.getDate()).padStart(2, '0');
  return `${prefix}${y}${m}${day}${String(seq).padStart(3, '0')}`;
}

export function splitQueueNumber(queueNumber) {
  if (!queueNumber) return { prefix: '', shortNumber: '-' };
  const q = String(queueNumber).trim();
  if (q.length <= 3) return { prefix: '', shortNumber: q };
  return {
    prefix: q.slice(0, -3),
    shortNumber: q.slice(-3)
  };
}

export function calculateAge(dateOfBirth) {
  if (!dateOfBirth) return '-';
  const today = new Date();
  const birth = new Date(dateOfBirth);
  let years = today.getFullYear() - birth.getFullYear();
  let months = today.getMonth() - birth.getMonth();
  if (months < 0) { years--; months += 12; }
  if (years > 0) return `${years} tahun`;
  return `${months} bulan`;
}

export function debounce(fn, delay = 300) {
  let timer;
  return (...args) => {
    clearTimeout(timer);
    timer = setTimeout(() => fn(...args), delay);
  };
}

export function isIgdClinic(clinic) {
  if (!clinic) return false;
  return (
    clinic.clinic_id === 'POL-IGD' ||
    String(clinic.kd_poli_bpjs || '').toUpperCase() === 'IGD' ||
    String(clinic.name || '').toUpperCase().includes('IGD')
  );
}

export function isIgdVisit(visit) {
  if (!visit) return false;
  return visit.visit_type === 'igd' || isIgdClinic(visit.clinics || { clinic_id: visit.clinic_id });
}

const NON_POLI_PATTERN = /(laboratorium|\blab\b|farmasi|apotek|radiologi|kasir|rawat\s*inap)/i;

/**
 * Mengidentifikasi unit penunjang (Lab, Farmasi/Apotek, Radiologi, Kasir, Ranap)
 * yang seharusnya tidak muncul sebagai Poli pelayanan pendaftaran.
 */
export function isNonPoliUnit(clinic) {
  if (!clinic) return false;
  return NON_POLI_PATTERN.test(String(clinic.name || ''));
}

/**
 * Menyaring daftar `clinics` agar hanya menyisakan Poli pelayanan aktif.
 */
export function filterClinicalPolis(clinics, { includeIgd = true } = {}) {
  return (clinics || []).filter((clinic) => {
    if (isNonPoliUnit(clinic)) return false;
    if (!includeIgd && isIgdClinic(clinic)) return false;
    return true;
  });
}
