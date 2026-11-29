export const ROLES = {
  super_admin: 'Super Admin',
  admin: 'Admin Puskesmas',
  registrasi: 'Registrasi',
  dokter: 'Dokter',
  perawat: 'Perawat',
  apoteker: 'Apoteker',
  lab_teknis: 'Lab Teknis',
  radiologi: 'Radiologi',
  kasir: 'Kasir',
  bidan: 'Bidan'
};

export const PUSKESMAS_ROLES = {
  admin: 'Admin Puskesmas',
  registrasi: 'Registrasi',
  dokter: 'Dokter',
  perawat: 'Perawat',
  apoteker: 'Apoteker',
  lab_teknis: 'Lab Teknis',
  radiologi: 'Radiologi',
  kasir: 'Kasir',
  bidan: 'Bidan'
};

export const IGD_TRIAGE_LEVELS = [
  { value: 'merah', label: 'Merah — Resusitasi / Emergensi', short: 'Merah (Emergensi)', badgeClass: 'bg-red-100 text-red-800 border-red-300', dotClass: 'bg-red-600' },
  { value: 'kuning', label: 'Kuning — Urgensi / Mendesak', short: 'Kuning (Urgensi)', badgeClass: 'bg-amber-100 text-amber-800 border-amber-300', dotClass: 'bg-amber-500' },
  { value: 'hijau', label: 'Hijau — Non-Urgensi', short: 'Hijau (Non-Urgensi)', badgeClass: 'bg-emerald-100 text-emerald-800 border-emerald-300', dotClass: 'bg-emerald-500' },
  { value: 'hitam', label: 'Hitam — DOA / Meninggal', short: 'Hitam (DOA)', badgeClass: 'bg-gray-200 text-gray-800 border-gray-400', dotClass: 'bg-gray-700' }
];

export const VISIT_TYPES = {
  rawat_jalan: 'Rawat Jalan',
  rawat_inap: 'Rawat Inap',
  igd: 'IGD/Rawat Darurat'
};

export const STATUS_PEMBAYARAN = {
  '0': 'Belum Bayar',
  '1': 'Sudah Bayar',
  '2': 'Gratis'
};

export const STATUS_PERIKSA = {
  '0': 'Belum Diperiksa',
  '1': 'Sudah Diperiksa'
};

export const STATUS_KELUAR = {
  '0': 'Masih di Puskesmas',
  '1': 'Sudah Keluar'
};

export const STATUS_ANTRIAN = {
  waiting: 'Menunggu',
  called: 'Dipanggil',
  in_progress: 'Sedang Diperiksa',
  completed: 'Selesai',
  cancelled: 'Batal'
};

export const DRUG_CATEGORIES = [
  'Antibiotik', 'Analgesik', 'Antipiretik', 'Antihistamin',
  'Antasida', 'Vitamin', 'Suplemen', 'Dermatologi',
  'Kardiovaskular', 'Respirasi', 'Endokrin', 'Neurologi',
  'Gastrointestinal', 'Oftalmologi', 'THT', 'Kontrasepsi', 'Lainnya'
];

export const DRUG_FUNDING_SOURCES = [
  { value: 'BLUD', label: 'BLUD' },
  { value: 'APBD', label: 'APBD' },
  { value: 'DAK', label: 'DAK' },
  { value: 'DROPING', label: 'Droping Dinkes' },
  { value: 'JKN', label: 'JKN / Kapitasi' },
  { value: 'HIBAH', label: 'Hibah' },
  { value: 'LAINNYA', label: 'Lainnya' }
];

export const DOSAGE_FORMS = [
  'Tablet', 'Kaplet', 'Kapsul', 'Sirup', 'Suspensi',
  'Botol', 'Injeksi', 'Salep/Krim', 'Tetes', 'Nebulizer', 'Sachet', 'Lainnya'
];

export const TARIFF_TYPES = [
  'Konsultasi', 'Tindakan', 'Laboratorium', 'Obat',
  'BMHP', 'Akomodasi', 'Visite Dokter', 'Lainnya'
];

export const PAYOR_TYPES = {
  bpjs: 'BPJS',
  insurance: 'Asuransi',
  personal: 'Pribadi',
  corporate: 'Perusahaan'
};

export const LAB_CATEGORIES = [
  'Hematologi', 'Kimia Darah', 'Imunologi', 'Urinalisa',
  'Feses', 'Mikrobiologi', 'Lainnya'
];

export const DISCHARGE_CONDITIONS = {
  sembuh: 'Sembuh',
  berobat_jalan: 'Berobat Jalan',
  rujuk: 'Rujuk',
  meninggal: 'Meninggal',
  lainnya: 'Lainnya'
};

export const BED_STATUS = {
  available: 'Tersedia',
  occupied: 'Terisi',
  reserved: 'Dipesan',
  maintenance: 'Perawatan'
};

export const ROOM_CLASSES = ['Kelas 1', 'Kelas 2', 'Kelas 3', 'VIP'];

export const NURSING_SHIFTS = {
  pagi: 'Pagi',
  siang: 'Siang',
  malam: 'Malam'
};

export const ADMISSION_TYPES = {
  plan: 'Terencana',
  emergency: 'Gawat Darurat',
  transfer: 'Rujukan'
};

export const REPORT_TYPES = {
  kunjungan: 'Laporan Kunjungan Pasien',
  sensus_harian: 'Sensus Harian Rawat Jalan',
  penyakit_top10: '10 Besar Penyakit',
  lb1: 'LB 1 - Registrasi dan Perawatan Pasien',
  lb4: 'LB 4 - Pelayanan Rawat Jalan',
  lab_harian: 'Sensus Harian Laboratorium',
  tindakan: 'Rekapitulasi Tindakan',
  pendapatan: 'Pendapatan Kasir'
};
