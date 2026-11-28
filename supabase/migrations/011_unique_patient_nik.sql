-- Migration: Unique Patient NIK per Puskesmas
-- =============================================
-- Menggabungkan data duplikat NIK yang sudah ada (jika ada) ke pasien paling awal,
-- lalu mencegah duplikasi NIK dalam Puskesmas yang sama via UNIQUE INDEX.

DO $$
DECLARE
  dup RECORD;
BEGIN
  -- Pastikan semua NIK dirapikan (trim) & string kosong jadi NULL
  UPDATE public.patients
  SET nik = NULLIF(trim(nik), '')
  WHERE nik IS NOT NULL;

  -- Untuk setiap (puskesmas_id, nik) yang duplikat, pindahkan relasi ke patient_id paling awal
  FOR dup IN
    WITH ranked AS (
      SELECT
        patient_id,
        puskesmas_id,
        nik,
        FIRST_VALUE(patient_id) OVER (
          PARTITION BY puskesmas_id, nik
          ORDER BY created_at ASC, patient_id ASC
        ) AS keep_patient_id,
        ROW_NUMBER() OVER (
          PARTITION BY puskesmas_id, nik
          ORDER BY created_at ASC, patient_id ASC
        ) AS rn
      FROM public.patients
      WHERE nik IS NOT NULL
    )
    SELECT patient_id AS dup_patient_id, keep_patient_id
    FROM ranked
    WHERE rn > 1
  LOOP
    UPDATE public.patient_visitations
    SET patient_id = dup.keep_patient_id
    WHERE patient_id = dup.dup_patient_id;

    UPDATE public.queue_numbers
    SET patient_id = dup.keep_patient_id
    WHERE patient_id = dup.dup_patient_id;

    UPDATE public.inpatient_admissions
    SET patient_id = dup.keep_patient_id
    WHERE patient_id = dup.dup_patient_id;

    DELETE FROM public.patients
    WHERE patient_id = dup.dup_patient_id;
  END LOOP;
END $$;

DROP INDEX IF EXISTS public.patients_nik_puskesmas_unique;
CREATE UNIQUE INDEX patients_nik_puskesmas_unique
  ON public.patients (puskesmas_id, nik)
  WHERE nik IS NOT NULL;
