# Standar Puskesmas (Tanpa Bridging SATUSEHAT & BPJS) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Menutup seluruh gap standar Puskesmas Kemenkes RI (Permenkes 24/2022 RME, UKP lengkap, Pelaporan SP3 LB1/LB4 & LPLPO, serta UKM esensial) sekaligus menyembunyikan seluruh fitur Bridging SATUSEHAT & BPJS melalui feature flag yang aman.

**Architecture:** Menggunakan centralized feature-flag module (`src/lib/config/features.js`) dengan `ENABLE_BRIDGING = false` dan `ENABLE_BPJS = false` agar seluruh kode/tabel bridging tetap aman tanpa tampil di UI maupun dapat diakses lewat URL. Setiap fitur baru (Consent, Audit Viewer, Surat/Rujukan, LPLPO/Etiket, SP3 LB1/LB4, UKM, Odontogram, MAR) dibangun modular dengan migrasi SQL multi-tenant (`puskesmas_id` + RLS) dan unit test Node (`node --test`).

**Tech Stack:** SvelteKit (Svelte 5 runes, `@sveltejs/adapter-static`), Tailwind CSS, Supabase (PostgreSQL + RLS + Realtime), `jspdf` + `jspdf-autotable`, Node 24 `node:test`.

**Spec:** [puskesmas_standards_gap_analysis.md](file:///C:/Users/ADMN/.gemini/antigravity/brain/93367f75-c684-41c8-bbfc-cb296fa5a290/puskesmas_standards_gap_analysis.md) (dengan revisi: **tanpa Bridging SATUSEHAT & BPJS**, dan opsi penjamin BPJS di Registrasi & Kasir ikut disembunyikan saat `ENABLE_BPJS = false`).

## Global Constraints
- `ENABLE_BRIDGING = false` dan `ENABLE_BPJS = false` di `src/lib/config/features.js`:
  - Tidak ada menu/tombol SATUSEHAT atau BPJS yang tampil di Sidebar, Kasir, Registrasi, maupun Laporan.
  - Akses langsung ke `/bridging/*` otomatis diarahkan (`goto`) ke `/` saat `ENABLE_BRIDGING === false`.
  - Di Registrasi & Kasir, opsi penjamin/metode bayar `bpjs` disembunyikan saat `ENABLE_BPJS === false` (hanya Umum / Tunai / Kartu / Transfer).
  - Kode & tabel database bridging/BPJS yang sudah ada **tidak dihapus** agar mudah diaktifkan kembali nanti.
- Semua tabel baru wajib multi-tenant (`puskesmas_id TEXT NOT NULL REFERENCES public.puskesmas(puskesmas_id)`) + RLS ketat.
- TDD wajib: tulis failing test di `tests/*.test.js` → verifikasi RED → implementasi minimal → verifikasi GREEN (`npm.cmd test` + `npm.cmd run check`).
- Format nomor antrian existing (`<Prefix><YYMMDD><001>`) tidak boleh berubah.

## Review Focus
1. **Fail-closed Auth (`src/lib/auth.js`)**: Saat query `profiles` gagal atau null, user **tidak boleh** diberi fallback `role: 'admin'` — harus fail-closed (`null` / redirect `/login`).
2. **RLS Privasi Klinis**: Role non-klinis (`kasir`, `registrasi`) tidak boleh bisa `SELECT` isi detail `assessments`, `cppt`, `patient_diagnoses`, atau `lab_analysis`.
3. **Hidden Bridging & BPJS Leak**: Tidak boleh ada tombol "Kirim ke BPJS", opsi payor BPJS, atau rute `/bridging/bpjs` & `/bridging/satusehat` yang bisa diakses saat flag `false`.
4. **Perhitungan LPLPO & LB1**: Stok akhir LPLPO (`stok_awal + penerimaan - pemakaian`) dan pengelompokan umur LB1 (12 kelompok umur Kemenkes + Kasus Baru/Lama + L/P) harus akurat tanpa double-counting.
5. **Z-Score Stunting & UKM**: Input berat/tinggi badan nol atau negatif pada modul Posyandu/Gizi harus ditolak dengan aman tanpa menghasilkan `NaN`/`Infinity`.

---

# FASE 1 (P0) — Hide Bridging/BPJS, Keamanan RBAC, RME Legal & Perbaikan Kritis

### Task 1: Feature Flag & Hide Bridging SATUSEHAT / BPJS
**Files:**
- Create: `src/lib/config/features.js`
- Create: `tests/featuresConfig.test.js`
- Modify: `src/routes/+layout.svelte`, `src/routes/bridging/bpjs/+page.svelte`, `src/routes/bridging/satusehat/+page.svelte`, `src/routes/registrasi/tambah/+page.svelte`, `src/routes/kasir/[visitId]/+page.svelte`, `src/lib/utils/constants.js`

**Interfaces:**
- Produces: `FEATURES = { ENABLE_BRIDGING: false, ENABLE_BPJS: false }`, `isBridgingEnabled()`, `isBpjsEnabled()`, `filterVisiblePayors(payors)`, `filterVisiblePaymentMethods(methods)`

- [ ] **Step 1: Write failing tests** di `tests/featuresConfig.test.js` memverifikasi default flag `false`, `filterVisiblePayors` membuang payor mengandung `BPJS`, dan `filterVisiblePaymentMethods` membuang `bpjs`.
- [ ] **Step 2: Run test (RED)** — `node --test tests/featuresConfig.test.js` → FAIL (`ERR_MODULE_NOT_FOUND`).
- [ ] **Step 3: Implement `src/lib/config/features.js`** dan terapkan:
  - Guard redirect di `+layout.svelte` & halaman `/bridging/*` jika `!isBridgingEnabled()` → `goto(appPath('/'))`.
  - Filter payor di `registrasi/tambah/+page.svelte` menggunakan `filterVisiblePayors(payors)`.
  - Sembunyikan metode bayar `bpjs` dan tombol `sendToBpjs` di `kasir/[visitId]/+page.svelte` jika `!isBpjsEnabled()`.
- [ ] **Step 4: Run verification (GREEN)** — `npm.cmd test` dan `npm.cmd run check` → PASS.

### Task 2: Perbaikan Keamanan Auth (Fail-Closed) & RLS Privasi Klinis
**Files:**
- Modify: `src/lib/auth.js`
- Create: `supabase/migrations/022_rbac_clinical_privacy_rls.sql`
- Create: `tests/authAndRlsSecurity.test.js`

**Interfaces:**
- Modifies: `getCurrentUser()` di `src/lib/auth.js` agar mengembalikan `null` jika `profile` tidak ditemukan/gagal fetch (menghapus fallback `role: 'admin'`).

- [ ] **Step 1: Write failing tests** di `tests/authAndRlsSecurity.test.js` memverifikasi `src/lib/auth.js` tidak lagi memiliki fallback `role: 'admin'` dan `022_rbac_clinical_privacy_rls.sql` membatasi `SELECT` pada `assessments`, `cppt`, `patient_diagnoses`, `lab_analysis` hanya untuk role klinis (`super_admin`, `admin`, `dokter`, `perawat`, `bidan`, `apoteker`, `lab_teknis`, `radiologi`).
- [ ] **Step 2: Run test (RED)** — `node --test tests/authAndRlsSecurity.test.js` → FAIL.
- [ ] **Step 3: Implement** perbaikan `getCurrentUser()` di `src/lib/auth.js` dan buat `supabase/migrations/022_rbac_clinical_privacy_rls.sql`.
- [ ] **Step 4: Run verification (GREEN)** — `npm.cmd test` dan `npm.cmd run check` → PASS.

### Task 3: Cetak Kwitansi Kasir & Perbaikan Broken Link Edit Registrasi
**Files:**
- Create: `src/lib/utils/receiptPrint.js`
- Create: `tests/receiptPrint.test.js`
- Modify: `src/routes/kasir/[visitId]/+page.svelte`
- Modify: `src/routes/registrasi/[visitId]/+page.svelte`

**Interfaces:**
- Produces: `buildReceiptHtml(invoice, visit, items, puskesmas)` dan `printReceipt(invoice, visit, items, puskesmas)` (XSS-safe HTML escaping, format thermal/A5).

- [ ] **Step 1: Write failing tests** di `tests/receiptPrint.test.js` memverifikasi `buildReceiptHtml` memuat nomor invoice, nama pasien, rincian item, total/diskon/netto, serta meng-escape karakter HTML (`<script>`).
- [ ] **Step 2: Run test (RED)** — `node --test tests/receiptPrint.test.js` → FAIL.
- [ ] **Step 3: Implement** `src/lib/utils/receiptPrint.js`, ganti stub `alert()` pada `printKwitansi()` di `kasir/[visitId]/+page.svelte`, dan ganti link 404 `/registrasi/${visitId}/edit` di `registrasi/[visitId]/+page.svelte` menjadi modal edit kunjungan inline (poli/dokter/keluhan).
- [ ] **Step 4: Run verification (GREEN)** — `npm.cmd test` dan `npm.cmd run check` → PASS.

### Task 4: General Consent & Informed Consent (Permenkes 24/2022)
**Files:**
- Create: `supabase/migrations/023_patient_consents.sql`
- Create: `src/lib/components/ConsentModal.svelte`
- Create: `tests/patientConsents.test.js`
- Modify: `src/routes/registrasi/tambah/+page.svelte`, `src/routes/rawat-jalan/[visitId]/+page.svelte`, `src/routes/rawat-inap/[admissionId]/+page.svelte`

**Interfaces:**
- DB Table: `public.patient_consents (id, puskesmas_id, patient_id, visit_id, consent_type CHECK ('general','informed_accept','informed_refuse'), procedure_name, signer_name, signer_relation, witness_name, notes, signed_at, created_by)`.

- [ ] **Step 1: Write failing tests** di `tests/patientConsents.test.js` memvalidasi migrasi `023_patient_consents.sql` (kolom, CHECK constraint, multi-tenant RLS).
- [ ] **Step 2: Run test (RED)** — `node --test tests/patientConsents.test.js` → FAIL.
- [ ] **Step 3: Implement** `023_patient_consents.sql`, `ConsentModal.svelte` (mendukung General Consent & Informed Consent + cetak), checkbox/modal General Consent di `registrasi/tambah/+page.svelte`, serta tombol Informed Consent di `rawat-jalan/[visitId]` & `rawat-inap/[admissionId]`.
- [ ] **Step 4: Run verification (GREEN)** — `npm.cmd test` dan `npm.cmd run check` → PASS.

### Task 5: Audit Trail Lengkap & Halaman Audit Viewer
**Files:**
- Create: `src/routes/admin/audit-logs/+page.svelte`
- Modify: `src/routes/registrasi/tambah/+page.svelte`, `src/routes/farmasi/resep/[id]/+page.svelte`, `src/routes/laboratorium/+page.svelte`, `src/routes/radiologi/+page.svelte`, `src/routes/kasir/[visitId]/+page.svelte`, `src/routes/+layout.svelte`

- [ ] **Step 1: Tambahkan pemanggilan `logAudit()`** pada aksi mutasi penting di Registrasi, Farmasi (dispense), Lab (simpan hasil), Radiologi (simpan expertise), dan Kasir (pembayaran).
- [ ] **Step 2: Buat halaman `src/routes/admin/audit-logs/+page.svelte`** (khusus `super_admin` & `admin`) dengan filter tanggal, aksi, tabel, pencarian user, dan ekspor CSV, serta tautkan di sidebar Administrasi (`+layout.svelte`).
- [ ] **Step 3: Run verification** — `npm.cmd test` dan `npm.cmd run check` → PASS.

---

# FASE 2 (P1) — Surat Keterangan/Rujukan, LPLPO/Etiket Farmasi & Laporan SP3 (LB1 & LB4)

### Task 6: Surat Keterangan (Sehat, Sakit, Kematian) & Surat Rujukan PDF
**Files:**
- Create: `supabase/migrations/024_medical_letters_and_referrals.sql`
- Create: `src/lib/utils/medicalLetterPdf.js`
- Create: `tests/medicalLetterPdf.test.js`
- Create: `src/lib/components/MedicalLetterModal.svelte`
- Modify: `src/routes/rawat-jalan/[visitId]/+page.svelte`, `src/routes/rawat-inap/[admissionId]/+page.svelte`

**Interfaces:**
- DB Table: `public.medical_letters (id, puskesmas_id, visit_id, patient_id, doctor_id, letter_type CHECK ('sehat','sakit','kematian','rujukan'), letter_number, content_json JSONB, issued_at)`.
- Produces: `generateLetterNumber(type, seq, date)`, `generateMedicalLetterPdf(letter, patient, doctor, puskesmas)` menggunakan `jspdf`.

- [ ] **Step 1: Write failing tests** di `tests/medicalLetterPdf.test.js` untuk `generateLetterNumber` dan validasi struktur migrasi `024_medical_letters_and_referrals.sql`.
- [ ] **Step 2: Run test (RED)** → FAIL.
- [ ] **Step 3: Implement** migrasi, generator PDF (`jspdf` dengan kop Puskesmas & blok tanda tangan dokter), `MedicalLetterModal.svelte`, dan tombol "Buat Surat / Rujukan" di Rawat Jalan & Rawat Inap.
- [ ] **Step 4: Run verification (GREEN)** — `npm.cmd test` dan `npm.cmd run check` → PASS.

### Task 7: LPLPO, Etiket Obat & PIO Farmasi
**Files:**
- Create: `src/lib/utils/lplpoCalculator.js`
- Create: `tests/lplpoCalculator.test.js`
- Create: `src/lib/utils/drugLabelPrint.js`
- Modify: `src/routes/farmasi/+page.svelte`, `src/routes/farmasi/resep/[id]/+page.svelte`

**Interfaces:**
- Produces: `calculateLplpoRows(drugs, stockLogs, periodStart, periodEnd)` → `[{ drug_id, name, unit, stok_awal, penerimaan, persediaan, pemakaian, sisa_stok, stok_optimum, permintaan }]`.

- [ ] **Step 1: Write failing tests** di `tests/lplpoCalculator.test.js` memverifikasi rumus `persediaan = stok_awal + penerimaan`, `sisa_stok = persediaan - pemakaian`, `stok_optimum = pemakaian * 1.5`, dan `permintaan = max(0, ceil(stok_optimum - sisa_stok))`.
- [ ] **Step 2: Run test (RED)** → FAIL.
- [ ] **Step 3: Implement** `lplpoCalculator.js`, tab **LPLPO** (export CSV & print) + badge alert obat near-EXP (<90 hari) di `farmasi/+page.svelte`, serta checklist **PIO (Telaah Resep)** & tombol **Cetak Etiket Obat** (`drugLabelPrint.js`) di `farmasi/resep/[id]/+page.svelte`.
- [ ] **Step 4: Run verification (GREEN)** — `npm.cmd test` dan `npm.cmd run check` → PASS.

### Task 8: Laporan Resmi SP3 Puskesmas (LB1 & LB4)
**Files:**
- Create: `src/lib/utils/sp3Reports.js`
- Create: `tests/sp3Reports.test.js`
- Modify: `src/routes/laporan/+page.svelte`

**Interfaces:**
- Produces: `getAgeGroupLB1(dateOfBirth, referenceDate)` (12 kelompok umur Kemenkes: `0-7hr`, `8-28hr`, `1bl-<1th`, `1-4th`, `5-9th`, `10-14th`, `15-19th`, `20-44th`, `45-54th`, `55-59th`, `60-69th`, `>=70th`), `aggregateLB1(diagnosesRows)`, `aggregateLB4(visits, labOrders, radOrders, admissions)`.

- [ ] **Step 1: Write failing tests** di `tests/sp3Reports.test.js` memverifikasi pemetaan batas 12 kelompok umur Kemenkes, pemisahan L/P, Kasus Baru vs Lama, dan rekap LB4.
- [ ] **Step 2: Run test (RED)** → FAIL.
- [ ] **Step 3: Implement** `sp3Reports.js` dan tambahkan tab **LB1 (Kesakitan)** dan **LB4 (Kegiatan Puskesmas)** di `src/routes/laporan/+page.svelte` lengkap dengan ekspor CSV & cetak PDF (`jspdf-autotable`).
- [ ] **Step 4: Run verification (GREEN)** — `npm.cmd test` dan `npm.cmd run check` → PASS.

---

# FASE 3 (P2) — Modul UKM Esensial & Pengayaan UKP

### Task 9: Migrasi Database & Service UKM (KIA/KB, Imunisasi, Posyandu/Gizi, P2P)
**Files:**
- Create: `supabase/migrations/025_ukm_modules.sql`
- Create: `src/lib/utils/ukmNutrition.js`
- Create: `tests/ukmNutrition.test.js`

**Interfaces:**
- DB Tables (semua multi-tenant `puskesmas_id` + RLS): `ukm_kia_anc`, `ukm_immunizations`, `ukm_nutrition_posyandu`, `ukm_p2p_surveillance`.
- Produces: `calculateBmiAndNutritionStatus(weightKg, heightCm, ageMonths)` (aman terhadap input `<= 0` / null, tidak pernah mengembalikan `NaN`).

- [ ] **Step 1: Write failing tests** di `tests/ukmNutrition.test.js` memverifikasi klasifikasi status gizi dasar, penanganan input `<= 0`/null, dan validasi struktur `025_ukm_modules.sql`.
- [ ] **Step 2: Run test (RED)** → FAIL.
- [ ] **Step 3: Implement** `025_ukm_modules.sql` dan `src/lib/utils/ukmNutrition.js`.
- [ ] **Step 4: Run verification (GREEN)** — `npm.cmd test` → PASS.

### Task 10: Halaman Modul UKM (`/ukm`)
**Files:**
- Create: `src/routes/ukm/+page.svelte`
- Modify: `src/routes/+layout.svelte`

- [ ] **Step 1: Implement `src/routes/ukm/+page.svelte`** dengan 4 tab utama:
  1. **KIA / ANC & KB** (Kohort ibu hamil K1–K6, TFU, DJJ, risiko tinggi, layanan KB).
  2. **Imunisasi** (IDL: HB0, BCG, Polio, DPT-HB-Hib, Campak/MR, nomor batch vaksin).
  3. **Posyandu & Gizi / Stunting** (antropometri BB/TB/LILA, hitung status gizi otomatis, PMT/Vit A).
  4. **P2P & Surveilans** (register penyakit menular TB/DBD/Diare/ISPA/Malaria, alert kasus berpotensi KLB).
- [ ] **Step 2: Tambahkan menu UKM** di sidebar `src/routes/+layout.svelte` (akses `super_admin`, `admin`, `bidan`, `perawat`, `dokter`).
- [ ] **Step 3: Run verification** — `npm.cmd test`, `npm.cmd run check`, `npm.cmd run build` → PASS.

### Task 11: Pengayaan UKP — Odontogram Poli Gigi & MAR Rawat Inap
**Files:**
- Create: `supabase/migrations/026_odontogram_and_mar.sql`
- Create: `src/lib/components/OdontogramChart.svelte`
- Modify: `src/routes/rawat-jalan/[visitId]/+page.svelte`, `src/routes/rawat-inap/[admissionId]/+page.svelte`

- [ ] **Step 1: Buat migrasi `026_odontogram_and_mar.sql`** (`patient_odontograms` + `inpatient_medication_logs` dengan RLS multi-tenant).
- [ ] **Step 2: Buat `OdontogramChart.svelte`** (diagram 32 gigi permanen FDI 11–48 dengan status karies/tambal/hilang/sisa akar) dan tampilkan otomatis di `rawat-jalan/[visitId]` ketika kunjungan berada di Poli Gigi.
- [ ] **Step 3: Tambahkan tab MAR (Pemberian Obat per Shift)** di `rawat-inap/[admissionId]/+page.svelte` untuk mencatat jadwal & konfirmasi pemberian obat pasien rawat inap.
- [ ] **Step 4: Run final verification** — `npm.cmd test`, `npm.cmd run check`, dan `npm.cmd run build` → 0 errors, all tests PASS.
