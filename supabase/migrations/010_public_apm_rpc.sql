-- Migration: Public APM (Anjungan Pendaftaran Mandiri) RPC Functions
-- =============================================
-- Memungkinkan pasien mendaftar antrian di /apm?pkm=<kode_atau_id> TANPA login,
-- tanpa membuka akses RLS tabel pasien/kunjungan ke publik (anon).

-- 1. Daftar Puskesmas aktif (info publik minimal)
CREATE OR REPLACE FUNCTION public.apm_list_puskesmas()
RETURNS TABLE (
  puskesmas_id TEXT,
  code TEXT,
  name TEXT,
  address TEXT,
  district TEXT,
  city TEXT
) AS $$
  SELECT puskesmas_id, code, name, address, district, city
  FROM public.puskesmas
  WHERE is_active = true
  ORDER BY name;
$$ LANGUAGE sql SECURITY DEFINER STABLE;

-- 2. Detail 1 Puskesmas + daftar poli aktifnya (berdasarkan puskesmas_id atau code)
CREATE OR REPLACE FUNCTION public.apm_get_puskesmas(p_key TEXT)
RETURNS JSONB AS $$
DECLARE
  v_pkm RECORD;
  v_clinics JSONB;
BEGIN
  SELECT puskesmas_id, code, name, address, district, city, phone
  INTO v_pkm
  FROM public.puskesmas
  WHERE is_active = true
    AND (lower(puskesmas_id) = lower(trim(p_key)) OR lower(code) = lower(trim(p_key)))
  LIMIT 1;

  IF NOT FOUND THEN
    RETURN NULL;
  END IF;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'clinic_id', c.clinic_id,
        'name', c.name,
        'description', c.description,
        'queue_prefix', c.queue_prefix,
        'max_queue_daily', c.max_queue_daily,
        'kd_poli_bpjs', c.kd_poli_bpjs,
        'kode_antrean', c.kode_antrean,
        'puskesmas_id', c.puskesmas_id
      ) ORDER BY c.name
    ),
    '[]'::jsonb
  )
  INTO v_clinics
  FROM public.clinics c
  WHERE c.puskesmas_id = v_pkm.puskesmas_id
    AND c.is_active = true;

  RETURN jsonb_build_object(
    'puskesmas', to_jsonb(v_pkm),
    'clinics', v_clinics
  );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER STABLE;

-- 3. Cari pasien berdasarkan NIK atau No RM khusus di 1 Puskesmas
CREATE OR REPLACE FUNCTION public.apm_find_patient(
  p_puskesmas_id TEXT,
  p_identifier TEXT
)
RETURNS JSONB AS $$
DECLARE
  v_q TEXT := trim(COALESCE(p_identifier, ''));
  v_patient RECORD;
BEGIN
  IF v_q = '' OR p_puskesmas_id IS NULL THEN
    RETURN NULL;
  END IF;

  SELECT patient_id, no_rm, full_name, gender, payor_id, puskesmas_id
  INTO v_patient
  FROM public.patients
  WHERE puskesmas_id = p_puskesmas_id
    AND (nik = v_q OR lower(no_rm) = lower(v_q))
  LIMIT 1;

  IF NOT FOUND THEN
    RETURN NULL;
  END IF;

  RETURN to_jsonb(v_patient);
END;
$$ LANGUAGE plpgsql SECURITY DEFINER STABLE;

-- 4. Daftarkan kunjungan & nomor antrian APM (terisolasi ke 1 Puskesmas)
CREATE OR REPLACE FUNCTION public.apm_register_queue(
  p_puskesmas_id TEXT,
  p_patient_id TEXT,
  p_clinic_id TEXT,
  p_queue_date DATE DEFAULT CURRENT_DATE
)
RETURNS JSONB AS $$
DECLARE
  v_pkm RECORD;
  v_patient RECORD;
  v_clinic RECORD;
  v_seq INTEGER;
  v_prefix TEXT;
  v_qnum TEXT;
  v_visit_type TEXT;
  v_visit_id TEXT;
BEGIN
  SELECT puskesmas_id, name INTO v_pkm
  FROM public.puskesmas
  WHERE puskesmas_id = p_puskesmas_id AND is_active = true;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Puskesmas tidak ditemukan atau tidak aktif';
  END IF;

  SELECT patient_id, payor_id INTO v_patient
  FROM public.patients
  WHERE patient_id = p_patient_id AND puskesmas_id = p_puskesmas_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Pasien tidak terdaftar di Puskesmas ini';
  END IF;

  SELECT clinic_id, name, queue_prefix, kd_poli_bpjs, kode_antrean INTO v_clinic
  FROM public.clinics
  WHERE clinic_id = p_clinic_id AND puskesmas_id = p_puskesmas_id AND is_active = true;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Poli tidak ditemukan di Puskesmas ini';
  END IF;

  SELECT COUNT(*) + 1 INTO v_seq
  FROM public.queue_numbers
  WHERE puskesmas_id = p_puskesmas_id
    AND clinic_id = p_clinic_id
    AND queue_date = p_queue_date;

  v_prefix := COALESCE(NULLIF(trim(v_clinic.queue_prefix), ''), 'A');
  v_qnum := v_prefix || to_char(p_queue_date, 'YYMMDD') || lpad(v_seq::text, 3, '0');

  IF v_clinic.clinic_id = 'POL-IGD'
     OR upper(COALESCE(v_clinic.kd_poli_bpjs, '')) = 'IGD'
     OR upper(COALESCE(v_clinic.name, '')) = 'IGD' THEN
    v_visit_type := 'igd';
  ELSE
    v_visit_type := 'rawat_jalan';
  END IF;

  INSERT INTO public.patient_visitations (
    puskesmas_id,
    patient_id,
    clinic_id,
    visit_date,
    queue_number,
    status_pembayaran,
    status_periksa,
    status_keluar,
    visit_type,
    payor_id,
    kd_poli_bpjs,
    kode_antrean,
    description
  ) VALUES (
    p_puskesmas_id,
    p_patient_id,
    p_clinic_id,
    now(),
    v_qnum,
    '0',
    '0',
    '0',
    v_visit_type,
    v_patient.payor_id,
    v_clinic.kd_poli_bpjs,
    v_clinic.kode_antrean,
    'Pendaftaran melalui APM'
  )
  RETURNING visit_id INTO v_visit_id;

  INSERT INTO public.queue_numbers (
    puskesmas_id,
    queue_date,
    queue_number,
    clinic_id,
    patient_id,
    visit_id,
    status
  ) VALUES (
    p_puskesmas_id,
    p_queue_date,
    v_qnum,
    p_clinic_id,
    p_patient_id,
    v_visit_id,
    'waiting'
  );

  RETURN jsonb_build_object(
    'visit_id', v_visit_id,
    'queue_number', v_qnum,
    'clinic_name', v_clinic.name,
    'puskesmas_name', v_pkm.name
  );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

GRANT EXECUTE ON FUNCTION public.apm_list_puskesmas() TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.apm_get_puskesmas(TEXT) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.apm_find_patient(TEXT, TEXT) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.apm_register_queue(TEXT, TEXT, TEXT, DATE) TO anon, authenticated;
