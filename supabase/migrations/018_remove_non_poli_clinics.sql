-- Migration: Exclude Non-Poli Support Units from Clinics (Poli)
-- ================================================================
-- Laboratorium, Farmasi / Apotek, Radiologi, Kasir, dan Rawat Inap adalah
-- unit penunjang / instalasi tersendiri (memiliki modul khusus) dan bukan Poli
-- pelayanan pendaftaran rawat jalan.

-- 1. Pastikan FK tariffs.clinic_id menggunakan ON DELETE SET NULL agar penghapusan poli aman
ALTER TABLE public.tariffs
  DROP CONSTRAINT IF EXISTS tariffs_clinic_id_fkey;

ALTER TABLE public.tariffs
  ADD CONSTRAINT tariffs_clinic_id_fkey
  FOREIGN KEY (clinic_id) REFERENCES public.clinics(clinic_id) ON DELETE SET NULL;

-- 2. Lepas tautan tarif yang sebelumnya mengarah ke unit penunjang di tabel clinics
UPDATE public.tariffs t
SET clinic_id = NULL
FROM public.clinics c
WHERE t.clinic_id = c.clinic_id
  AND c.name ~* '(laboratorium|\blab\b|farmasi|apotek|radiologi|kasir|rawat\s*inap)';

-- 3. Kosongkan default_clinic_name katalog tarif untuk kategori unit penunjang
UPDATE public.tariff_catalogs
SET default_clinic_name = NULL
WHERE default_clinic_name IS NOT NULL
  AND default_clinic_name ~* '(laboratorium|\blab\b|farmasi|apotek|radiologi|kasir|rawat\s*inap)';

-- 4. Hapus unit penunjang dari daftar Poli (clinics) bila tidak memiliki riwayat kunjungan/antrean
DELETE FROM public.clinics c
WHERE c.name ~* '(laboratorium|\blab\b|farmasi|apotek|radiologi|kasir|rawat\s*inap)'
  AND NOT EXISTS (SELECT 1 FROM public.patient_visitations v WHERE v.clinic_id = c.clinic_id)
  AND NOT EXISTS (SELECT 1 FROM public.queue_numbers q WHERE q.clinic_id = c.clinic_id);

-- 5. Perbarui seed poli default Puskesmas baru (hanya Poli klinis & IGD, tanpa Lab/Farmasi)
CREATE OR REPLACE FUNCTION public.seed_default_puskesmas_clinics(p_puskesmas_id TEXT)
RETURNS VOID AS $$
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'Hanya Super Admin yang dapat melakukan seed data puskesmas';
  END IF;

  INSERT INTO public.clinics (puskesmas_id, name, description, queue_prefix, max_queue_daily, kd_poli_bpjs, kode_antrean)
  VALUES
    (p_puskesmas_id, 'Poli Umum', 'Pelayanan Umum', 'U', 60, 'INT', 'A'),
    (p_puskesmas_id, 'Poli Anak', 'Pediatri', 'A', 40, 'ANA', 'B'),
    (p_puskesmas_id, 'Poli KIA', 'Kesehatan Ibu dan Anak', 'K', 40, 'OBG', 'C'),
    (p_puskesmas_id, 'Poli Gigi', 'Kedokteran Gigi', 'G', 30, 'GIG', 'J'),
    (p_puskesmas_id, 'IGD', 'Instalasi Gawat Darurat', 'E', 30, 'IGD', 'E');
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- 6. Pastikan RPC APM hanya menampilkan Poli Rawat Jalan (tanpa unit penunjang & IGD)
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
    AND c.is_active = true
    AND COALESCE(UPPER(c.kd_poli_bpjs), '') <> 'IGD'
    AND c.name !~* '(^|\s)IGD(\s|$)'
    AND c.name !~* '(laboratorium|\blab\b|farmasi|apotek|radiologi|kasir|rawat\s*inap)';

  RETURN jsonb_build_object(
    'puskesmas', to_jsonb(v_pkm),
    'clinics', v_clinics
  );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER STABLE;
