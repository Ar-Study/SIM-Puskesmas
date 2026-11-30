-- Migration: Comprehensive Multi-Tenant Dummy Data Across All Menus & Scenarios
-- =============================================================================
-- Mengisi data dummy realistis & saling terhubung untuk setiap Puskesmas aktif
-- (PKM-DEFAULT / Puskesmas Utama dan PKM-5862EA / Puskesmas Mandiri) pada:
--   - Master Data (Poli termasuk IGD, Dokter/Staff termasuk Radiologi, Obat & Batch, Kamar & Bed)
--   - Registrasi & Antrean
--   - IGD / Gawat Darurat (Triase Merah & Kuning)
--   - Rawat Jalan / Poli (Menunggu & Selesai Periksa, Asesmen, CPPT, Diagnosa)
--   - Laboratorium (Order Masuk, Diproses, & Selesai beserta Lab Analysis)
--   - Radiologi (Order Masuk & Selesai beserta Hasil Bacaan / Impression)
--   - Farmasi (Resep Pending & Sudah Diambil beserta Mutasi Stok)
--   - Kasir / Billing (Belum Bayar & Lunas mencakup Tindakan + Lab + Radiologi + Obat)
--   - Rawat Inap (Sedang Dirawat lengkap dengan Observasi TTV & Asuhan Keperawatan, serta Riwayat Pulang)
--   - Rekam Medis & Laporan (KPI, 10 Besar Penyakit, Farmasi, Tindakan & Pendapatan)

DO $$
DECLARE
  v_pkm RECORD;
  v_tag TEXT;
  v_today DATE := CURRENT_DATE;
  v_now TIMESTAMPTZ := now();

  -- Clinics
  v_pol_umum TEXT;
  v_pol_anak TEXT;
  v_pol_gigi TEXT;
  v_pol_igd TEXT;

  -- Employees
  v_doc_umum TEXT;
  v_doc_anak TEXT;
  v_doc_gigi TEXT;
  v_nrs_1 TEXT;

  -- Tariffs
  v_trf_kons_du TEXT;
  v_trf_kons_gigi TEXT;
  v_trf_tambal TEXT;
  v_trf_infus TEXT;
  v_trf_nebul TEXT;
  v_trf_visite TEXT;

  -- Drugs
  v_drg_pct TEXT;
  v_drg_amox TEXT;
  v_drg_omep TEXT;
  v_drg_amlo TEXT;
  v_drg_cet TEXT;
  v_drg_salb TEXT;
  v_drg_rl TEXT;
  v_drg_ibu TEXT;

  -- Catalogs
  v_cat_lab_dl INTEGER;
  v_cat_lab_gds INTEGER;
  v_cat_lab_urin INTEGER;
  v_cat_rad_thorax INTEGER;
  v_cat_rad_usg INTEGER;
  v_cat_rad_ekg INTEGER;
  v_cat_rad_dental INTEGER;

  -- Rooms & Beds
  v_room_1 TEXT;
  v_room_2 TEXT;
  v_bed_occ TEXT;
  v_bed_avail TEXT;

  -- Patients
  v_pat1 TEXT;
  v_pat2 TEXT;
  v_pat3 TEXT;
  v_pat4 TEXT;
  v_pat5 TEXT;
  v_pat6 TEXT;
  v_pat7 TEXT;
  v_pat8 TEXT;

  -- Visits
  v_vst1 TEXT;
  v_vst2 TEXT;
  v_vst3 TEXT;
  v_vst4 TEXT;
  v_vst5 TEXT;
  v_vst6 TEXT;
  v_vst7 TEXT;

  -- Admissions
  v_adm_active TEXT;
  v_adm_disch TEXT;

  -- Helper IDs
  v_lab_ord_id INTEGER;
  v_rx_id INTEGER;
  v_inv_id TEXT;
BEGIN
  -- Lookup global catalog IDs once
  SELECT id INTO v_cat_lab_dl FROM public.lab_test_catalog WHERE test_name ILIKE '%Darah Lengkap%' ORDER BY id LIMIT 1;
  SELECT id INTO v_cat_lab_gds FROM public.lab_test_catalog WHERE test_name ILIKE '%Gula Darah Sewaktu%' ORDER BY id LIMIT 1;
  SELECT id INTO v_cat_lab_urin FROM public.lab_test_catalog WHERE test_name ILIKE '%Urine Lengkap%' ORDER BY id LIMIT 1;

  SELECT id INTO v_cat_rad_thorax FROM public.radiology_test_catalog WHERE test_name ILIKE '%Thorax PA%' ORDER BY id LIMIT 1;
  SELECT id INTO v_cat_rad_usg FROM public.radiology_test_catalog WHERE test_name ILIKE '%USG Abdomen%' ORDER BY id LIMIT 1;
  SELECT id INTO v_cat_rad_ekg FROM public.radiology_test_catalog WHERE test_name ILIKE '%EKG%' ORDER BY id LIMIT 1;
  SELECT id INTO v_cat_rad_dental FROM public.radiology_test_catalog WHERE test_name ILIKE '%Dental%' ORDER BY id LIMIT 1;

  FOR v_pkm IN (SELECT puskesmas_id, code, name FROM public.puskesmas WHERE is_active = true ORDER BY created_at) LOOP
    v_tag := upper(regexp_replace(v_pkm.puskesmas_id, '[^A-Za-z0-9]', '', 'g'));
    v_tag := substr(v_tag, 1, 10);

    -- Skip if dummy visits for this puskesmas already seeded
    v_vst1 := 'VST-DM-' || v_tag || '-01';
    IF EXISTS (SELECT 1 FROM public.patient_visitations WHERE visit_id = v_vst1) THEN
      CONTINUE;
    END IF;

    -- --------------------------------------------------------
    -- A. ENSURE CLINICS EXIST (Poli Umum, Anak, Gigi, IGD)
    -- --------------------------------------------------------
    SELECT clinic_id INTO v_pol_umum FROM public.clinics WHERE puskesmas_id = v_pkm.puskesmas_id AND name ILIKE '%Poli Umum%' LIMIT 1;
    IF v_pol_umum IS NULL THEN
      v_pol_umum := 'POL-DM-' || v_tag || '-UMU';
      INSERT INTO public.clinics (clinic_id, puskesmas_id, name, description, queue_prefix, max_queue_daily, kd_poli_bpjs, kode_antrean, is_active)
      VALUES (v_pol_umum, v_pkm.puskesmas_id, 'Poli Umum', 'Pelayanan Umum', 'U', 60, 'INT', 'U', true)
      ON CONFLICT (clinic_id) DO NOTHING;
    END IF;

    SELECT clinic_id INTO v_pol_anak FROM public.clinics WHERE puskesmas_id = v_pkm.puskesmas_id AND name ILIKE '%Poli Anak%' LIMIT 1;
    IF v_pol_anak IS NULL THEN
      v_pol_anak := 'POL-DM-' || v_tag || '-ANA';
      INSERT INTO public.clinics (clinic_id, puskesmas_id, name, description, queue_prefix, max_queue_daily, kd_poli_bpjs, kode_antrean, is_active)
      VALUES (v_pol_anak, v_pkm.puskesmas_id, 'Poli Anak', 'Pediatri', 'A', 40, 'ANA', 'A', true)
      ON CONFLICT (clinic_id) DO NOTHING;
    END IF;

    SELECT clinic_id INTO v_pol_gigi FROM public.clinics WHERE puskesmas_id = v_pkm.puskesmas_id AND name ILIKE '%Poli Gigi%' LIMIT 1;
    IF v_pol_gigi IS NULL THEN
      v_pol_gigi := 'POL-DM-' || v_tag || '-GIG';
      INSERT INTO public.clinics (clinic_id, puskesmas_id, name, description, queue_prefix, max_queue_daily, kd_poli_bpjs, kode_antrean, is_active)
      VALUES (v_pol_gigi, v_pkm.puskesmas_id, 'Poli Gigi', 'Kedokteran Gigi', 'G', 30, 'GIG', 'G', true)
      ON CONFLICT (clinic_id) DO NOTHING;
    END IF;

    SELECT clinic_id INTO v_pol_igd FROM public.clinics WHERE puskesmas_id = v_pkm.puskesmas_id AND (kd_poli_bpjs = 'IGD' OR name ILIKE '%IGD%') LIMIT 1;
    IF v_pol_igd IS NULL THEN
      v_pol_igd := 'POL-DM-' || v_tag || '-IGD';
      INSERT INTO public.clinics (clinic_id, puskesmas_id, name, description, queue_prefix, max_queue_daily, kd_poli_bpjs, kode_antrean, is_active)
      VALUES (v_pol_igd, v_pkm.puskesmas_id, 'IGD', 'Instalasi Gawat Darurat', 'E', 40, 'IGD', 'E', true)
      ON CONFLICT (clinic_id) DO NOTHING;
    END IF;

    -- --------------------------------------------------------
    -- B. ENSURE STAFF / EMPLOYEES EXIST
    -- --------------------------------------------------------
    SELECT employee_id INTO v_doc_umum FROM public.employees WHERE puskesmas_id = v_pkm.puskesmas_id AND role = 'dokter' ORDER BY created_at LIMIT 1;
    IF v_doc_umum IS NULL THEN
      v_doc_umum := 'EMP-DM-' || v_tag || '-D1';
      INSERT INTO public.employees (employee_id, puskesmas_id, full_name, role, gender, phone, specialization, is_active)
      VALUES
        (v_doc_umum, v_pkm.puskesmas_id, 'dr. Hendra Wijaya', 'dokter', 'L', '081210001001', 'Dokter Umum & IGD', true),
        ('EMP-DM-' || v_tag || '-D2', v_pkm.puskesmas_id, 'dr. Ratna Kusuma, Sp.A', 'dokter', 'P', '081210001002', 'Anak', true),
        ('EMP-DM-' || v_tag || '-D3', v_pkm.puskesmas_id, 'drg. Arif Pratama', 'dokter', 'L', '081210001003', 'Gigi', true),
        ('EMP-DM-' || v_tag || '-N1', v_pkm.puskesmas_id, 'Ns. Sari Rahmawati, S.Kep', 'perawat', 'P', '081210001004', 'Perawat IGD & Ranap', true),
        ('EMP-DM-' || v_tag || '-B1', v_pkm.puskesmas_id, 'Bd. Lestari Ningrum, S.Tr.Keb', 'bidan', 'P', '081210001005', 'KIA & Kebidanan', true),
        ('EMP-DM-' || v_tag || '-L1', v_pkm.puskesmas_id, 'Bagus Setiawan, A.Md.AK', 'lab_teknis', 'L', '081210001006', 'Analis Laboratorium', true),
        ('EMP-DM-' || v_tag || '-R1', v_pkm.puskesmas_id, 'dr. Nanda Permana, Sp.Rad', 'radiologi', 'P', '081210001007', 'Radiologi Diagnostik', true),
        ('EMP-DM-' || v_tag || '-F1', v_pkm.puskesmas_id, 'apt. Riko Saputra, S.Farm', 'apoteker', 'L', '081210001008', 'Farmasi Klinis', true),
        ('EMP-DM-' || v_tag || '-K1', v_pkm.puskesmas_id, 'Dina Marlina', 'kasir', 'P', '081210001009', 'Kasir & Billing', true)
      ON CONFLICT (employee_id) DO NOTHING;
    ELSE
      -- Ensure a radiology staff exists for puskesmas
      INSERT INTO public.employees (employee_id, puskesmas_id, full_name, role, gender, phone, specialization, is_active)
      VALUES ('EMP-DM-' || v_tag || '-R1', v_pkm.puskesmas_id, 'dr. Nanda Permana, Sp.Rad', 'radiologi', 'P', '081210001007', 'Radiologi Diagnostik', true)
      ON CONFLICT (employee_id) DO NOTHING;
    END IF;

    SELECT employee_id INTO v_doc_anak FROM public.employees WHERE puskesmas_id = v_pkm.puskesmas_id AND role = 'dokter' OFFSET 1 LIMIT 1;
    v_doc_anak := COALESCE(v_doc_anak, v_doc_umum);
    SELECT employee_id INTO v_doc_gigi FROM public.employees WHERE puskesmas_id = v_pkm.puskesmas_id AND role = 'dokter' AND specialization ILIKE '%gigi%' LIMIT 1;
    v_doc_gigi := COALESCE(v_doc_gigi, v_doc_umum);
    SELECT employee_id INTO v_nrs_1 FROM public.employees WHERE puskesmas_id = v_pkm.puskesmas_id AND role = 'perawat' LIMIT 1;

    -- --------------------------------------------------------
    -- C. ENSURE TARIFFS & DRUGS & BATCHES EXIST
    -- --------------------------------------------------------
    SELECT tariff_id INTO v_trf_kons_du FROM public.tariffs WHERE puskesmas_id = v_pkm.puskesmas_id AND name ILIKE '%Konsultasi Dokter Umum%' LIMIT 1;
    IF v_trf_kons_du IS NULL THEN
      PERFORM public.seed_default_puskesmas_tariffs(v_pkm.puskesmas_id);
      SELECT tariff_id INTO v_trf_kons_du FROM public.tariffs WHERE puskesmas_id = v_pkm.puskesmas_id AND name ILIKE '%Konsultasi Dokter Umum%' LIMIT 1;
    END IF;
    SELECT tariff_id INTO v_trf_kons_gigi FROM public.tariffs WHERE puskesmas_id = v_pkm.puskesmas_id AND name ILIKE '%Konsultasi Dokter Gigi%' LIMIT 1;
    SELECT tariff_id INTO v_trf_tambal FROM public.tariffs WHERE puskesmas_id = v_pkm.puskesmas_id AND name ILIKE '%Tambal Gigi%' LIMIT 1;
    SELECT tariff_id INTO v_trf_infus FROM public.tariffs WHERE puskesmas_id = v_pkm.puskesmas_id AND name ILIKE '%Infus%' LIMIT 1;
    SELECT tariff_id INTO v_trf_nebul FROM public.tariffs WHERE puskesmas_id = v_pkm.puskesmas_id AND name ILIKE '%Nebulisasi%' LIMIT 1;
    SELECT tariff_id INTO v_trf_visite FROM public.tariffs WHERE puskesmas_id = v_pkm.puskesmas_id AND name ILIKE '%Visite%' LIMIT 1;

    v_trf_kons_du := COALESCE(v_trf_kons_du, (SELECT tariff_id FROM public.tariffs WHERE puskesmas_id = v_pkm.puskesmas_id LIMIT 1));
    v_trf_kons_gigi := COALESCE(v_trf_kons_gigi, v_trf_kons_du);
    v_trf_tambal := COALESCE(v_trf_tambal, v_trf_kons_du);
    v_trf_infus := COALESCE(v_trf_infus, v_trf_kons_du);
    v_trf_nebul := COALESCE(v_trf_nebul, v_trf_kons_du);
    v_trf_visite := COALESCE(v_trf_visite, v_trf_kons_du);

    -- Seed key drugs per puskesmas (respecting unique (puskesmas_id, catalog_id))
    INSERT INTO public.drugs (drug_id, puskesmas_id, catalog_id, name, generic_name, category, unit, buy_price, sell_price, stock, min_stock, funding_source, expiry_date, is_active)
    VALUES
      ('DRG-DM-' || v_tag || '-01', v_pkm.puskesmas_id, 'CAT-DRG-001', 'Paracetamol 500mg', 'Paracetamol', 'Analgesik', 'tablet', 200, 500, 800, 100, 'APBD', v_today + 365, true),
      ('DRG-DM-' || v_tag || '-02', v_pkm.puskesmas_id, 'CAT-DRG-002', 'Amoxicillin 500mg', 'Amoxicillin', 'Antibiotik', 'kaplet', 800, 1500, 450, 50, 'DAK', v_today + 300, true),
      ('DRG-DM-' || v_tag || '-03', v_pkm.puskesmas_id, 'CAT-DRG-003', 'Omeprazol 20mg', 'Omeprazol', 'Gastrointestinal', 'kaplet', 500, 1000, 320, 30, 'BLUD', v_today + 280, true),
      ('DRG-DM-' || v_tag || '-04', v_pkm.puskesmas_id, 'CAT-DRG-005', 'Amlodipine 5mg', 'Amlodipine', 'Kardiovaskular', 'tablet', 600, 1200, 400, 40, 'JKN', v_today + 400, true),
      ('DRG-DM-' || v_tag || '-05', v_pkm.puskesmas_id, 'CAT-DRG-006', 'Cetirizine 10mg', 'Cetirizine', 'Antihistamin', 'tablet', 300, 700, 260, 25, 'BLUD', v_today + 320, true),
      ('DRG-DM-' || v_tag || '-06', v_pkm.puskesmas_id, 'CAT-DRG-007', 'Salbutamol Nebulizer', 'Salbutamol', 'Respirasi', 'kotak', 15000, 25000, 45, 10, 'DROPING', v_today + 240, true),
      ('DRG-DM-' || v_tag || '-07', v_pkm.puskesmas_id, 'CAT-DRG-008', 'Ringer Lactat 500ml', 'Ringer Lactat', 'Infus', 'botol', 8000, 15000, 180, 20, 'APBD', v_today + 350, true),
      ('DRG-DM-' || v_tag || '-08', v_pkm.puskesmas_id, 'CAT-DRG-015', 'Ibuprofen 400mg', 'Ibuprofen', 'Analgesik', 'tablet', 250, 600, 420, 50, 'BLUD', v_today + 380, true)
    ON CONFLICT DO NOTHING;

    SELECT drug_id INTO v_drg_pct FROM public.drugs WHERE puskesmas_id = v_pkm.puskesmas_id AND name ILIKE '%Paracetamol%' LIMIT 1;
    SELECT drug_id INTO v_drg_amox FROM public.drugs WHERE puskesmas_id = v_pkm.puskesmas_id AND name ILIKE '%Amoxicillin%' LIMIT 1;
    SELECT drug_id INTO v_drg_omep FROM public.drugs WHERE puskesmas_id = v_pkm.puskesmas_id AND name ILIKE '%Omeprazol%' LIMIT 1;
    SELECT drug_id INTO v_drg_amlo FROM public.drugs WHERE puskesmas_id = v_pkm.puskesmas_id AND name ILIKE '%Amlodipine%' LIMIT 1;
    SELECT drug_id INTO v_drg_cet FROM public.drugs WHERE puskesmas_id = v_pkm.puskesmas_id AND name ILIKE '%Cetirizine%' LIMIT 1;
    SELECT drug_id INTO v_drg_salb FROM public.drugs WHERE puskesmas_id = v_pkm.puskesmas_id AND name ILIKE '%Salbutamol%' LIMIT 1;
    SELECT drug_id INTO v_drg_rl FROM public.drugs WHERE puskesmas_id = v_pkm.puskesmas_id AND name ILIKE '%Ringer Lactat%' LIMIT 1;
    SELECT drug_id INTO v_drg_ibu FROM public.drugs WHERE puskesmas_id = v_pkm.puskesmas_id AND name ILIKE '%Ibuprofen%' LIMIT 1;

    -- Ensure drug batches exist for FEFO
    IF v_drg_pct IS NOT NULL THEN
      INSERT INTO public.drug_batches (batch_id, puskesmas_id, drug_id, batch_number, expiry_date, funding_source, qty_initial, qty_remaining, buy_price)
      VALUES
        ('BCH-DM-' || v_tag || '-01', v_pkm.puskesmas_id, v_drg_pct, 'PCT-26A', v_today + 365, 'APBD', 500, 500, 200),
        ('BCH-DM-' || v_tag || '-02', v_pkm.puskesmas_id, v_drg_amox, 'AMX-26B', v_today + 300, 'DAK', 300, 300, 800),
        ('BCH-DM-' || v_tag || '-03', v_pkm.puskesmas_id, v_drg_amlo, 'AML-26C', v_today + 400, 'JKN', 350, 350, 600)
      ON CONFLICT DO NOTHING;
    END IF;

    -- --------------------------------------------------------
    -- D. ENSURE INPATIENT ROOMS & BEDS EXIST
    -- --------------------------------------------------------
    v_room_1 := 'RMR-DM-' || v_tag || '-M1';
    v_room_2 := 'RMR-DM-' || v_tag || '-A1';
    INSERT INTO public.inpatient_rooms (room_id, puskesmas_id, name, class, floor, notes, is_active)
    VALUES
      (v_room_1, v_pkm.puskesmas_id, 'Kamar Melati', 'Kelas 1', '2', 'Ruang perawatan kelas 1', true),
      (v_room_2, v_pkm.puskesmas_id, 'Kamar Anggrek', 'Kelas 2', '2', 'Ruang perawatan kelas 2', true)
    ON CONFLICT (room_id) DO NOTHING;

    v_bed_occ := 'BED-DM-' || v_tag || '-01';
    v_bed_avail := 'BED-DM-' || v_tag || '-02';
    INSERT INTO public.inpatient_beds (bed_id, puskesmas_id, room_id, bed_number, status, is_active)
    VALUES
      (v_bed_occ, v_pkm.puskesmas_id, v_room_1, 'A1', 'occupied', true),
      (v_bed_avail, v_pkm.puskesmas_id, v_room_1, 'A2', 'available', true),
      ('BED-DM-' || v_tag || '-03', v_pkm.puskesmas_id, v_room_2, 'B1', 'available', true),
      ('BED-DM-' || v_tag || '-04', v_pkm.puskesmas_id, v_room_2, 'B2', 'available', true)
    ON CONFLICT DO NOTHING;

    -- --------------------------------------------------------
    -- E. SEED 8 REALISTIC PATIENTS
    -- --------------------------------------------------------
    v_pat1 := 'PAS-DM-' || v_tag || '-01';
    v_pat2 := 'PAS-DM-' || v_tag || '-02';
    v_pat3 := 'PAS-DM-' || v_tag || '-03';
    v_pat4 := 'PAS-DM-' || v_tag || '-04';
    v_pat5 := 'PAS-DM-' || v_tag || '-05';
    v_pat6 := 'PAS-DM-' || v_tag || '-06';
    v_pat7 := 'PAS-DM-' || v_tag || '-07';
    v_pat8 := 'PAS-DM-' || v_tag || '-08';

    INSERT INTO public.patients (patient_id, puskesmas_id, no_rm, full_name, gender, date_of_birth, nik, phone, address, city, blood_type, payor_id, insurance_number, created_at)
    VALUES
      (v_pat1, v_pkm.puskesmas_id, 'RM' || v_tag || '01', 'Ahmad Fauzan', 'L', '1988-04-12', '3201' || substr(md5(v_tag || '01'), 1, 12), '081234500101', 'Jl. Merdeka No. 14', 'Bandung', 'O', 'PAY-BPJS1', '0001122334401', v_now),
      (v_pat2, v_pkm.puskesmas_id, 'RM' || v_tag || '02', 'Siti Aminah', 'P', '1993-09-23', '3201' || substr(md5(v_tag || '02'), 1, 12), '081234500102', 'Jl. Sudirman No. 28', 'Bandung', 'A', 'PAY-PRIBADI', NULL, v_now),
      (v_pat3, v_pkm.puskesmas_id, 'RM' || v_tag || '03', 'Bambang Hermanto', 'L', '1965-01-30', '3201' || substr(md5(v_tag || '03'), 1, 12), '081234500103', 'Jl. Asia Afrika No. 7', 'Bandung', 'B', 'PAY-BPJS2', '0001122334403', v_now),
      (v_pat4, v_pkm.puskesmas_id, 'RM' || v_tag || '04', 'Rina Kartika', 'P', '1997-06-15', '3201' || substr(md5(v_tag || '04'), 1, 12), '081234500104', 'Jl. Cihampelas No. 55', 'Bandung', 'AB', 'PAY-BPJS1', '0001122334404', v_now - interval '1 day'),
      (v_pat5, v_pkm.puskesmas_id, 'RM' || v_tag || '05', 'Ananda Rizky Pratama', 'L', '2018-11-05', '3201' || substr(md5(v_tag || '05'), 1, 12), '081234500105', 'Jl. Dago No. 89', 'Bandung', 'O', 'PAY-BPJS3', '0001122334405', v_now - interval '1 day'),
      (v_pat6, v_pkm.puskesmas_id, 'RM' || v_tag || '06', 'Dewi Anggraini', 'P', '1990-02-19', '3201' || substr(md5(v_tag || '06'), 1, 12), '081234500106', 'Jl. Setiabudi No. 41', 'Bandung', 'A', 'PAY-PRIBADI', NULL, v_now - interval '2 days'),
      (v_pat7, v_pkm.puskesmas_id, 'RM' || v_tag || '07', 'Slamet Riyadi', 'L', '1972-08-08', '3201' || substr(md5(v_tag || '07'), 1, 12), '081234500107', 'Jl. Buah Batu No. 102', 'Bandung', 'B', 'PAY-ASURANSI1', 'ASR-889901', v_now - interval '3 days'),
      (v_pat8, v_pkm.puskesmas_id, 'RM' || v_tag || '08', 'Nurul Hidayah', 'P', '1995-12-01', '3201' || substr(md5(v_tag || '08'), 1, 12), '081234500108', 'Jl. Sukajadi No. 19', 'Bandung', 'O', 'PAY-BPJS1', '0001122334408', v_now)
    ON CONFLICT (patient_id) DO NOTHING;

    -- --------------------------------------------------------
    -- F. 7 END-TO-END VISITS COVERING ALL SCENARIOS
    -- --------------------------------------------------------
    v_vst1 := 'VST-DM-' || v_tag || '-01'; -- Rajal Menunggu Antrean (Hari Ini)
    v_vst2 := 'VST-DM-' || v_tag || '-02'; -- Rajal Selesai + Lab + Radiologi + Resep Pending + Invoice Unpaid (Hari Ini)
    v_vst3 := 'VST-DM-' || v_tag || '-03'; -- IGD Triase Merah dalam penanganan (Hari Ini)
    v_vst4 := 'VST-DM-' || v_tag || '-04'; -- IGD Triase Kuning -> Rawat Inap Aktif (Admitted)
    v_vst5 := 'VST-DM-' || v_tag || '-05'; -- Rajal Selesai + Lab & Radiologi Selesai + Resep Dispensed + Lunas (1 hari lalu)
    v_vst6 := 'VST-DM-' || v_tag || '-06'; -- Poli Gigi + Rontgen Dental Selesai + Lunas Umum (2 hari lalu)
    v_vst7 := 'VST-DM-' || v_tag || '-07'; -- Rawat Inap Sudah Pulang / Sembuh (3 hari lalu)

    INSERT INTO public.patient_visitations (
      visit_id, puskesmas_id, patient_id, clinic_id, doctor_id,
      visit_date, queue_number, status_pembayaran, status_periksa, status_keluar,
      visit_type, triage_level, triage_notes, payor_id, kd_poli_bpjs, description, in_date, exit_date
    ) VALUES
      (v_vst1, v_pkm.puskesmas_id, v_pat1, v_pol_umum, v_doc_umum, v_now - interval '20 minutes', 'U' || to_char(v_today, 'YYMMDD') || '001', '0', '0', '0', 'rawat_jalan', NULL, NULL, 'PAY-BPJS1', 'INT', 'Demam dan batuk 3 hari', v_now - interval '20 minutes', NULL),
      (v_vst2, v_pkm.puskesmas_id, v_pat2, v_pol_umum, v_doc_umum, v_now - interval '1 hour', 'U' || to_char(v_today, 'YYMMDD') || '002', '0', '1', '0', 'rawat_jalan', NULL, NULL, 'PAY-PRIBADI', 'INT', 'Nyeri ulu hati, mual & pusing', v_now - interval '1 hour', NULL),
      (v_vst3, v_pkm.puskesmas_id, v_pat3, v_pol_igd, v_doc_umum, v_now - interval '35 minutes', 'E' || to_char(v_today, 'YYMMDD') || '001', '0', '0', '0', 'igd', 'merah', 'Sesak napas berat & mengi akut (SpO2 89%)', 'PAY-BPJS2', 'IGD', 'Sesak napas berat, riwayat asma', v_now - interval '35 minutes', NULL),
      (v_vst4, v_pkm.puskesmas_id, v_pat4, v_pol_igd, v_doc_umum, v_now - interval '4 hours', 'E' || to_char(v_today, 'YYMMDD') || '002', '0', '1', '0', 'igd', 'kuning', 'Demam tinggi hari ke-4 + dehidrasi sedang', 'PAY-BPJS1', 'IGD', 'Suspek DBD / Observasi Rawat Inap', v_now - interval '4 hours', NULL),
      (v_vst5, v_pkm.puskesmas_id, v_pat5, v_pol_anak, v_doc_anak, v_now - interval '1 day', 'A' || to_char(v_today - 1, 'YYMMDD') || '001', '1', '1', '1', 'rawat_jalan', NULL, NULL, 'PAY-BPJS3', 'ANA', 'Batuk berdahak & demam pada anak', v_now - interval '1 day', v_now - interval '22 hours'),
      (v_vst6, v_pkm.puskesmas_id, v_pat6, v_pol_gigi, v_doc_gigi, v_now - interval '2 days', 'G' || to_char(v_today - 2, 'YYMMDD') || '001', '1', '1', '1', 'rawat_jalan', NULL, NULL, 'PAY-PRIBADI', 'GIG', 'Sakit gigi geraham kanan bawah', v_now - interval '2 days', v_now - interval '46 hours'),
      (v_vst7, v_pkm.puskesmas_id, v_pat7, v_pol_umum, v_doc_umum, v_now - interval '3 days', 'U' || to_char(v_today - 3, 'YYMMDD') || '001', '1', '1', '1', 'rawat_inap', NULL, NULL, 'PAY-ASURANSI1', 'INT', 'Hipertensi urgensi & diare akut, dirawat inap hingga pulih', v_now - interval '3 days', v_now - interval '6 hours')
    ON CONFLICT (visit_id) DO NOTHING;

    -- Queue Numbers
    INSERT INTO public.queue_numbers (puskesmas_id, queue_date, queue_number, clinic_id, patient_id, visit_id, status)
    VALUES
      (v_pkm.puskesmas_id, v_today, 'U' || to_char(v_today, 'YYMMDD') || '001', v_pol_umum, v_pat1, v_vst1, 'waiting'),
      (v_pkm.puskesmas_id, v_today, 'U' || to_char(v_today, 'YYMMDD') || '002', v_pol_umum, v_pat2, v_vst2, 'completed'),
      (v_pkm.puskesmas_id, v_today, 'E' || to_char(v_today, 'YYMMDD') || '001', v_pol_igd, v_pat3, v_vst3, 'in_progress'),
      (v_pkm.puskesmas_id, v_today, 'E' || to_char(v_today, 'YYMMDD') || '002', v_pol_igd, v_pat4, v_vst4, 'completed');

    -- Assessments
    INSERT INTO public.assessments (visit_id, puskesmas_id, subjective, objective, height, weight, blood_pressure_sistolik, blood_pressure_diastolik, heart_rate, temperature, respiratory_rate, gcs, spo2)
    VALUES
      (v_vst2, v_pkm.puskesmas_id, 'Nyeri epigastrium sejak kemarin malam, mual (+), muntah 1x', 'Compos mentis, nyeri tekan epigastrium (+)', 160, 56, 118, 78, 84, 36.8, 18, 15, 98),
      (v_vst3, v_pkm.puskesmas_id, 'Sesak napas mendadak sejak 2 jam lalu, napas berbunyi', 'Tampak sesak, wheezing ekspirasi bilateral (+/+), retraksi ringan', 166, 68, 145, 92, 112, 37.1, 28, 15, 89),
      (v_vst4, v_pkm.puskesmas_id, 'Demam tinggi mendadak 4 hari, lemah, nafsu makan turun', 'Turgor kulit agak menurun, petechiae (+) pada lengan', 158, 52, 100, 70, 104, 38.7, 22, 15, 97),
      (v_vst5, v_pkm.puskesmas_id, 'Batuk pilek 4 hari disertai demam subfebris', 'Faring hiperemis (+), ronki (-/-)', 115, 21, 95, 65, 98, 37.9, 24, 15, 99),
      (v_vst6, v_pkm.puskesmas_id, 'Nyeri gigi 46 berdenyut terutama saat makan manis/dingin', 'Karies profunda gigi 46, perkusi (+)', 162, 54, 120, 80, 78, 36.6, 18, 15, 99),
      (v_vst7, v_pkm.puskesmas_id, 'Pusing berputar, BAB cair 6x/hari, lemas', 'TD awal 170/100 mmHg, bising usus meningkat', 169, 72, 170, 100, 96, 37.6, 20, 15, 97);

    -- CPPT
    INSERT INTO public.cppt (visit_id, puskesmas_id, subyektif, obyektif, assessment, planning)
    VALUES
      (v_vst2, v_pkm.puskesmas_id, 'Nyeri ulu hati berkurang setelah istirahat', 'KU cukup, TD 118/78, N 84', 'Gastritis akut + suspek dispepsia', 'Cek lab GDS, USG Abdomen, terapi Omeprazol + Paracetamol'),
      (v_vst3, v_pkm.puskesmas_id, 'Sesak napas berat saat datang ke IGD', 'SpO2 89% -> membaik ke 96% pasca nebulisasi', 'Asma eksaserbasi akut berat', 'O2 nasal kanul 4 lpm, Nebulisasi Salbutamol, Foto Thorax PA'),
      (v_vst5, v_pkm.puskesmas_id, 'Demam sudah turun pasca antipiretik', 'Anak aktif, batuk masih sesekali', 'ISPA Akut (J06)', 'Amoxicillin syrup/kaplet 5 hari, Paracetamol k/p');

    -- Diagnoses
    INSERT INTO public.patient_diagnoses (visit_id, puskesmas_id, diagnosis_id, diagnosis_type)
    VALUES
      (v_vst2, v_pkm.puskesmas_id, 'DX-K29', 'primer'),
      (v_vst3, v_pkm.puskesmas_id, 'DX-J45', 'primer'),
      (v_vst4, v_pkm.puskesmas_id, 'DX-A09', 'primer'),
      (v_vst5, v_pkm.puskesmas_id, 'DX-J06', 'primer'),
      (v_vst6, v_pkm.puskesmas_id, 'DX-M54', 'sekunder'),
      (v_vst7, v_pkm.puskesmas_id, 'DX-I10', 'primer'),
      (v_vst7, v_pkm.puskesmas_id, 'DX-A09', 'sekunder');

    -- Treatment Bills
    INSERT INTO public.treatment_bills (visit_id, puskesmas_id, tariff_id, quantity, unit_price, amount, description)
    VALUES
      (v_vst2, v_pkm.puskesmas_id, v_trf_kons_du, 1, 25000, 25000, 'Konsultasi Dokter Umum'),
      (v_vst3, v_pkm.puskesmas_id, v_trf_nebul, 1, 25000, 25000, 'Nebulisasi IGD'),
      (v_vst3, v_pkm.puskesmas_id, v_trf_infus, 1, 35000, 35000, 'Pemasangan Infus IGD'),
      (v_vst4, v_pkm.puskesmas_id, v_trf_infus, 1, 35000, 35000, 'Pemasangan Infus'),
      (v_vst5, v_pkm.puskesmas_id, v_trf_kons_du, 1, 25000, 25000, 'Konsultasi Dokter Anak / Umum'),
      (v_vst6, v_pkm.puskesmas_id, v_trf_kons_gigi, 1, 30000, 30000, 'Konsultasi Dokter Gigi'),
      (v_vst6, v_pkm.puskesmas_id, v_trf_tambal, 1, 75000, 75000, 'Tambal Gigi'),
      (v_vst7, v_pkm.puskesmas_id, v_trf_visite, 2, 25000, 50000, 'Visite Dokter Rawat Inap (2 hari)');

    -- Lab Orders (ordered, in_progress, and completed + lab_analysis)
    INSERT INTO public.lab_orders (visit_id, puskesmas_id, catalog_id, test_name, category, order_date, status, notes)
    VALUES
      (v_vst2, v_pkm.puskesmas_id, v_cat_lab_gds, 'Gula Darah Sewaktu (GDS)', 'Kimia Darah', v_now - interval '45 minutes', 'ordered', 'Cek GDS awal'),
      (v_vst3, v_pkm.puskesmas_id, v_cat_lab_dl, 'Darah Lengkap (Hb, Ht, Leukosit, Trombosit)', 'Hematologi', v_now - interval '25 minutes', 'in_progress', 'Cito IGD');

    INSERT INTO public.lab_orders (visit_id, puskesmas_id, catalog_id, test_name, category, order_date, status, notes, completed_at)
    VALUES (v_vst5, v_pkm.puskesmas_id, v_cat_lab_dl, 'Darah Lengkap (Hb, Ht, Leukosit, Trombosit)', 'Hematologi', v_now - interval '23 hours', 'completed', 'Selesai diperiksa', v_now - interval '22 hours')
    RETURNING id INTO v_lab_ord_id;

    INSERT INTO public.lab_analysis (lab_order_id, puskesmas_id, analysis_name, category, normal_value, result, unit, flag)
    VALUES
      (v_lab_ord_id, v_pkm.puskesmas_id, 'Hemoglobin (Hb)', 'Hematologi', '11.5 - 15.5', '12.6', 'g/dL', 'normal'),
      (v_lab_ord_id, v_pkm.puskesmas_id, 'Leukosit', 'Hematologi', '4.500 - 13.500', '14.200', '/uL', 'high'),
      (v_lab_ord_id, v_pkm.puskesmas_id, 'Trombosit', 'Hematologi', '150.000 - 450.000', '285.000', '/uL', 'normal');

    INSERT INTO public.lab_orders (visit_id, puskesmas_id, catalog_id, test_name, category, order_date, status, notes, completed_at)
    VALUES (v_vst4, v_pkm.puskesmas_id, v_cat_lab_urin, 'Urine Lengkap', 'Urinalisa', v_now - interval '3 hours', 'ordered', 'Evaluasi hidrasi', NULL);

    -- Radiology Orders (ordered, in_progress, and completed with findings/impression)
    INSERT INTO public.radiology_orders (visit_id, puskesmas_id, catalog_id, test_name, modality, category, clinical_indication, order_date, status, findings, impression, completed_at)
    VALUES
      (v_vst2, v_pkm.puskesmas_id, v_cat_rad_usg, 'USG Abdomen Lengkap', 'USG', 'Ultrasonografi', 'Nyeri epigastrium berulang, curiga gastritis/kolelitiasis', v_now - interval '40 minutes', 'ordered', NULL, NULL, NULL),
      (v_vst3, v_pkm.puskesmas_id, v_cat_rad_thorax, 'Foto Thorax PA', 'X-Ray', 'Radiografi Konvensional', 'Sesak napas akut IGD, singkirkan pneumotoraks/infiltrat', v_now - interval '20 minutes', 'in_progress', NULL, NULL, NULL),
      (v_vst3, v_pkm.puskesmas_id, v_cat_rad_ekg, 'EKG 12 Lead (Elektrokardiografi)', 'EKG', 'Diagnostik Jantung', 'Takikardi IGD (HR 112x/m)', v_now - interval '18 minutes', 'completed', 'Irama sinus takikardi HR 110x/menit, aksis normal, tidak tampak elevasi/depresi segmen ST.', 'Sinus takikardi, tidak ada tanda iskemia akut.', v_now - interval '10 minutes'),
      (v_vst6, v_pkm.puskesmas_id, v_cat_rad_dental, 'Foto Dental Periapikal / Panoramik', 'X-Ray', 'Radiologi Gigi', 'Evaluasi kedalaman karies gigi 46 sebelum penambalan', v_now - interval '47 hours', 'completed', 'Tampak radiolusensi mahkota gigi 46 mencapai dentin dalam, lamina dura intak, tidak ada abses periapikal.', 'Karies profunda gigi 46 tanpa keterlibatan periapikal.', v_now - interval '46 hours');

    -- Prescriptions & Items (Pending for vst2 & vst3, Dispensed for vst5 & vst6)
    INSERT INTO public.prescriptions (visit_id, puskesmas_id, prescription_type, status, doctor_id, notes, created_at)
    VALUES (v_vst2, v_pkm.puskesmas_id, 'rajal', 'pending', v_doc_umum, 'Diminum sebelum makan (Omeprazol)', v_now - interval '35 minutes')
    RETURNING id INTO v_rx_id;

    INSERT INTO public.prescription_items (prescription_id, puskesmas_id, drug_id, quantity, dosage, frequency, duration, instruction, unit_price, total_price, is_dispensed)
    VALUES
      (v_rx_id, v_pkm.puskesmas_id, v_drg_omep, 10, '20mg', '2x sehari', '5 hari', '20mg 2x sehari sebelum makan', 1000, 10000, false),
      (v_rx_id, v_pkm.puskesmas_id, v_drg_pct, 10, '500mg', '3x sehari', '3 hari', '500mg bila nyeri/demam', 500, 5000, false);

    INSERT INTO public.prescriptions (visit_id, puskesmas_id, prescription_type, status, doctor_id, notes, created_at)
    VALUES (v_vst3, v_pkm.puskesmas_id, 'rajal', 'pending', v_doc_umum, 'Obat emergensi IGD', v_now - interval '15 minutes')
    RETURNING id INTO v_rx_id;

    INSERT INTO public.prescription_items (prescription_id, puskesmas_id, drug_id, quantity, dosage, frequency, duration, instruction, unit_price, total_price, is_dispensed)
    VALUES
      (v_rx_id, v_pkm.puskesmas_id, v_drg_salb, 1, '1 respul', 'nebul', '1 hari', 'Nebulisasi IGD', 25000, 25000, false),
      (v_rx_id, v_pkm.puskesmas_id, v_drg_rl, 1, '500ml', 'IVFD', '1 hari', 'Infus 20 tpm', 15000, 15000, false);

    INSERT INTO public.prescriptions (visit_id, puskesmas_id, prescription_type, status, doctor_id, notes, created_at, dispensed_at)
    VALUES (v_vst5, v_pkm.puskesmas_id, 'rajal', 'dispensed', v_doc_anak, 'Habiskan antibiotik', v_now - interval '23 hours', v_now - interval '22 hours')
    RETURNING id INTO v_rx_id;

    INSERT INTO public.prescription_items (prescription_id, puskesmas_id, drug_id, quantity, dosage, frequency, duration, instruction, unit_price, total_price, is_dispensed)
    VALUES
      (v_rx_id, v_pkm.puskesmas_id, v_drg_amox, 10, '500mg', '3x sehari', '5 hari', '3x1 sesudah makan', 1500, 15000, true),
      (v_rx_id, v_pkm.puskesmas_id, v_drg_cet, 6, '10mg', '1x sehari', '6 hari', '1x1 malam hari', 700, 4200, true);

    INSERT INTO public.prescriptions (visit_id, puskesmas_id, prescription_type, status, doctor_id, notes, created_at, dispensed_at)
    VALUES (v_vst6, v_pkm.puskesmas_id, 'rajal', 'dispensed', v_doc_gigi, 'Analgesik pasca tindakan gigi', v_now - interval '46 hours', v_now - interval '45 hours')
    RETURNING id INTO v_rx_id;

    INSERT INTO public.prescription_items (prescription_id, puskesmas_id, drug_id, quantity, dosage, frequency, duration, instruction, unit_price, total_price, is_dispensed)
    VALUES
      (v_rx_id, v_pkm.puskesmas_id, v_drg_ibu, 10, '400mg', '3x sehari', '3 hari', '3x1 sesudah makan bila nyeri', 600, 6000, true);

    -- Inpatient Admissions (1 Admitted active + 1 Discharged history)
    v_adm_active := 'RIN-DM-' || v_tag || '-01';
    v_adm_disch := 'RIN-DM-' || v_tag || '-02';

    INSERT INTO public.inpatient_admissions (
      admission_id, puskesmas_id, visit_id, patient_id, bed_id, doctor_id,
      admission_type, admission_date, status, notes
    ) VALUES (
      v_adm_active, v_pkm.puskesmas_id, v_vst4, v_pat4, v_bed_occ, v_doc_umum,
      'emergency', v_now - interval '3 hours', 'admitted', 'Masuk dari IGD untuk observasi cairan & trombosit'
    ) ON CONFLICT (admission_id) DO NOTHING;

    INSERT INTO public.vital_sign_observations (admission_id, visit_id, puskesmas_id, observed_at, blood_pressure_sistolik, blood_pressure_diastolik, heart_rate, temperature, respiratory_rate, spo2, gcs, weight, notes)
    VALUES
      (v_adm_active, v_vst4, v_pkm.puskesmas_id, v_now - interval '3 hours', 100, 70, 104, 38.7, 22, 97, 15, 52, 'Observasi awal masuk ruang Melati'),
      (v_adm_active, v_vst4, v_pkm.puskesmas_id, v_now - interval '2 hours', 105, 70, 98, 38.1, 20, 98, 15, 52, 'Pasca loading RL 500ml & Paracetamol'),
      (v_adm_active, v_vst4, v_pkm.puskesmas_id, v_now - interval '1 hour', 110, 74, 92, 37.6, 19, 98, 15, 52, 'Demam turun bertahap, asupan oral cukup'),
      (v_adm_active, v_vst4, v_pkm.puskesmas_id, v_now - interval '15 minutes', 112, 76, 86, 37.2, 18, 99, 15, 52, 'Kondisi stabil, keluhan lemas membaik');

    INSERT INTO public.nursing_care_plans (admission_id, visit_id, puskesmas_id, care_date, shift, subjective, objective, nursing_diagnosis, goal, intervention, implementation, evaluation)
    VALUES
      (v_adm_active, v_vst4, v_pkm.puskesmas_id, v_today, 'pagi', 'Pasien mengeluh demam dan lemas', 'Suhu 38.7 C, akral hangat, infus RL terpasang lancar', 'Hipertermia berhubungan dengan proses infeksi', 'Suhu tubuh membaik (< 37.5 C) dalam 6 jam', 'Monitor TTV tiap 2 jam, kompres hangat, kolaborasi antipiretik & rehidrasi IV', 'Dilakukan pemasangan infus RL 20 tpm dan pemberian Paracetamol', 'Suhu turun ke 37.6 C, pasien tampak lebih nyaman'),
      (v_adm_active, v_vst4, v_pkm.puskesmas_id, v_today, 'siang', 'Pasien mengatakan pusing berkurang dan sudah bisa makan bubur', 'TD 112/76, N 86, Suhu 37.2 C, turgor kulit baik', 'Risiko defisit volume cairan membaik', 'Keseimbangan cairan terjaga', 'Pantau balance cairan & tanda perdarahan', 'Edukasi minum air putih 2 liter/hari & pantau urin output', 'Masalah teratasi sebagian, observasi lanjut');

    INSERT INTO public.inpatient_admissions (
      admission_id, puskesmas_id, visit_id, patient_id, bed_id, doctor_id,
      admission_type, admission_date, discharge_date, status, discharge_condition, discharge_summary, notes
    ) VALUES (
      v_adm_disch, v_pkm.puskesmas_id, v_vst7, v_pat7, v_bed_avail, v_doc_umum,
      'transfer', v_now - interval '3 days', v_now - interval '6 hours', 'discharged', 'sembuh',
      'Tekanan darah terkontrol (130/80 mmHg), diare berhenti, pasien pulang dalam keadaan stabil dengan obat antihipertensi oral.',
      'Pulang sembuh setelah 3 hari perawatan'
    ) ON CONFLICT (admission_id) DO NOTHING;

    -- Mark paid invoices cleanly for vst5, vst6, vst7 (trigger already created billing_invoices with exact totals!)
    UPDATE public.billing_invoices
    SET
      status = 'paid',
      paid_amount = net_amount,
      payment_method = 'bpjs',
      payment_note = 'Klaim BPJS Kesehatan',
      paid_at = v_now - interval '22 hours'
    WHERE visit_id = v_vst5;

    UPDATE public.billing_invoices
    SET
      status = 'paid',
      paid_amount = net_amount,
      payment_method = 'cash',
      payment_note = 'Pembayaran tunai loket kasir',
      paid_at = v_now - interval '45 hours'
    WHERE visit_id = v_vst6;

    UPDATE public.billing_invoices
    SET
      status = 'paid',
      paid_amount = net_amount,
      payment_method = 'transfer',
      payment_note = 'Lunas asuransi / transfer saat pulang ranap',
      paid_at = v_now - interval '6 hours'
    WHERE visit_id = v_vst7;
  END LOOP;
END $$;
