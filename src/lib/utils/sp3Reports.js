export const LB1_AGE_GROUPS = [
  '0-7hr',
  '8-28hr',
  '1bl-<1th',
  '1-4th',
  '5-9th',
  '10-14th',
  '15-19th',
  '20-44th',
  '45-54th',
  '55-59th',
  '60-69th',
  '>=70th'
];

/**
 * Determine Kemenkes SP3 LB1 age group from date of birth and reference date.
 * @param {string|Date|null|undefined} dateOfBirth
 * @param {string|Date} [referenceDate]
 * @returns {string|null}
 */
export function getAgeGroupLB1(dateOfBirth, referenceDate = new Date()) {
  if (!dateOfBirth) return null;
  const dob = new Date(dateOfBirth);
  const ref = new Date(referenceDate || new Date());
  if (Number.isNaN(dob.getTime()) || Number.isNaN(ref.getTime())) return null;

  const msPerDay = 24 * 60 * 60 * 1000;
  const diffDays = Math.max(0, Math.floor((ref.getTime() - dob.getTime()) / msPerDay));

  if (diffDays <= 7) return '0-7hr';
  if (diffDays <= 28) return '8-28hr';

  let years = ref.getUTCFullYear() - dob.getUTCFullYear();
  const monthDiff = ref.getUTCMonth() - dob.getUTCMonth();
  if (monthDiff < 0 || (monthDiff === 0 && ref.getUTCDate() < dob.getUTCDate())) {
    years -= 1;
  }

  if (years < 1) return '1bl-<1th';
  if (years <= 4) return '1-4th';
  if (years <= 9) return '5-9th';
  if (years <= 14) return '10-14th';
  if (years <= 19) return '15-19th';
  if (years <= 44) return '20-44th';
  if (years <= 54) return '45-54th';
  if (years <= 59) return '55-59th';
  if (years <= 69) return '60-69th';
  return '>=70th';
}

function normalizeGender(raw) {
  const g = String(raw || '').trim().toLowerCase();
  if (g === 'l' || g === 'laki-laki' || g === 'laki' || g === 'male' || g === 'm') return 'L';
  if (g === 'p' || g === 'perempuan' || g === 'female' || g === 'f') return 'P';
  return null;
}

function normalizeCaseType(row) {
  const visit = row?.patient_visitations || {};
  const rawType = String(row?.case_type ?? visit?.case_type ?? '').trim().toLowerCase();
  if (rawType === 'lama' || rawType === 'old') return 'lama';
  if (rawType === 'baru' || rawType === 'new') return 'baru';

  if (row?.is_new_case === false || visit?.is_new_case === false) return 'lama';
  return 'baru';
}

/**
 * Aggregate patient_diagnoses rows into SP3 LB1 morbidity format.
 * @param {Array<any>} diagnosesRows
 */
export function aggregateLB1(diagnosesRows = []) {
  const map = new Map();

  for (const row of diagnosesRows || []) {
    const code = row?.diagnoses?.code || row?.code || 'LAINNYA';
    const name = row?.diagnoses?.name || row?.name || 'Tidak diketahui';
    const key = `${code}::${name}`;

    let entry = map.get(key);
    if (!entry) {
      const ageGroups = {};
      for (const grp of LB1_AGE_GROUPS) {
        ageGroups[grp] = 0;
      }
      entry = {
        code,
        name,
        ageGroups,
        L: 0,
        P: 0,
        baru: 0,
        lama: 0,
        total: 0
      };
      map.set(key, entry);
    }

    const visit = row?.patient_visitations || {};
    const patient = visit?.patients || row?.patients || {};
    const dob = patient?.date_of_birth ?? row?.date_of_birth;
    const visitDate = visit?.visit_date ?? row?.visit_date ?? new Date();

    const ageGroup = getAgeGroupLB1(dob, visitDate);
    if (ageGroup && Object.prototype.hasOwnProperty.call(entry.ageGroups, ageGroup)) {
      entry.ageGroups[ageGroup] += 1;
    }

    const gender = normalizeGender(patient?.gender ?? row?.gender);
    if (gender === 'L') entry.L += 1;
    else if (gender === 'P') entry.P += 1;

    const caseType = normalizeCaseType(row);
    if (caseType === 'lama') entry.lama += 1;
    else entry.baru += 1;

    entry.total += 1;
  }

  return Array.from(map.values()).sort((a, b) => {
    if (b.total !== a.total) return b.total - a.total;
    return String(a.code).localeCompare(String(b.code));
  });
}

/**
 * Aggregate visits, lab orders, radiology orders, inpatient admissions, and referral letters into SP3 LB4 summary.
 * @param {Array<any>} visits
 * @param {Array<any>} labOrders
 * @param {Array<any>} radOrders
 * @param {Array<any>} admissions
 * @param {Array<any>} [referralLetters]
 */
export function aggregateLB4(visits = [], labOrders = [], radOrders = [], admissions = [], referralLetters = []) {
  const visitList = visits || [];
  const labList = labOrders || [];
  const radList = radOrders || [];
  const admList = admissions || [];
  const refLetterList = referralLetters || [];

  let rawatJalan = 0;
  let igd = 0;
  let ranapFromVisits = 0;
  let rujukan = 0;
  /** @type {Record<string, number>} */
  const byClinic = {};

  for (const v of visitList) {
    const type = String(v?.visit_type || '').toLowerCase();
    if (type === 'rawat_jalan') {
      rawatJalan += 1;
      const clinicName = v?.clinics?.name || v?.clinic_name || 'Poli Umum';
      byClinic[clinicName] = (byClinic[clinicName] || 0) + 1;
    } else if (type === 'igd') {
      igd += 1;
    } else if (type === 'rawat_inap') {
      ranapFromVisits += 1;
    }

    const discharge = String(
      v?.status_pulang ?? v?.discharge_status ?? v?.referral_status ?? ''
    ).toLowerCase();
    if (discharge.includes('rujuk')) {
      rujukan += 1;
    }
  }

  for (const adm of admList) {
    const cond = String(adm?.discharge_condition || '').toLowerCase();
    if (cond.includes('rujuk')) {
      rujukan += 1;
    }
  }

  for (const letter of refLetterList) {
    const lType = String(letter?.letter_type || 'rujukan').toLowerCase();
    if (lType === 'rujukan') {
      rujukan += 1;
    }
  }

  const rawatInap = admList.length > 0 ? admList.length : ranapFromVisits;
  const lab = labList.length;
  const radiologi = radList.length;
  const totalKunjungan = visitList.length;

  const items = [
    { kategori: 'Pelayanan Rawat Jalan', kegiatan: 'Kunjungan Rawat Jalan (Poliklinik)', jumlah: rawatJalan },
    ...Object.entries(byClinic).map(([clinicName, count]) => ({
      kategori: 'Rincian Poliklinik',
      kegiatan: clinicName,
      jumlah: count
    })),
    { kategori: 'Pelayanan Gawat Darurat', kegiatan: 'Kunjungan IGD', jumlah: igd },
    { kategori: 'Pelayanan Rawat Inap', kegiatan: 'Pasien Rawat Inap', jumlah: rawatInap },
    { kategori: 'Penunjang Diagnostik', kegiatan: 'Pemeriksaan Laboratorium', jumlah: lab },
    { kategori: 'Penunjang Diagnostik', kegiatan: 'Pemeriksaan Radiologi', jumlah: radiologi },
    { kategori: 'Rujukan', kegiatan: 'Pasien Dirujuk (FKRTL / RS)', jumlah: rujukan }
  ];

  return {
    rawatJalan,
    igd,
    rawatInap,
    lab,
    radiologi,
    rujukan,
    totalKunjungan,
    byClinic,
    items
  };
}

function csvEscape(val) {
  return `"${String(val ?? '').replace(/"/g, '""')}"`;
}

/**
 * Build CSV string for SP3 LB1 morbidity report.
 * @param {Array<any>} lb1Rows
 */
export function buildLB1Csv(lb1Rows = []) {
  const headers = [
    'Kode ICD-10',
    'Nama Penyakit',
    ...LB1_AGE_GROUPS,
    'L',
    'P',
    'Baru',
    'Lama',
    'Total'
  ];

  const rows = (lb1Rows || []).map((r) => [
    r.code,
    r.name,
    ...LB1_AGE_GROUPS.map((grp) => r.ageGroups?.[grp] ?? 0),
    r.L ?? 0,
    r.P ?? 0,
    r.baru ?? 0,
    r.lama ?? 0,
    r.total ?? 0
  ]);

  return [
    headers.map(csvEscape).join(','),
    ...rows.map((r) => r.map(csvEscape).join(','))
  ].join('\r\n');
}

/**
 * Build CSV string for SP3 LB4 Puskesmas activity report.
 * @param {any} lb4Summary
 */
export function buildLB4Csv(lb4Summary) {
  const headers = ['Kategori', 'Kegiatan', 'Jumlah'];
  const items = lb4Summary?.items || [];
  const rows = items.map((item) => [item.kategori, item.kegiatan, item.jumlah]);

  return [
    headers.map(csvEscape).join(','),
    ...rows.map((r) => r.map(csvEscape).join(','))
  ].join('\r\n');
}
