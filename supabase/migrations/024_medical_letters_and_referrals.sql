-- Migration: Medical Letters (Surat Keterangan Sehat, Sakit, Kematian) & Surat Rujukan
-- ======================================================================================

CREATE TABLE IF NOT EXISTS public.medical_letters (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  puskesmas_id TEXT NOT NULL REFERENCES public.puskesmas(puskesmas_id) ON DELETE CASCADE DEFAULT public.get_user_puskesmas_id(),
  patient_id TEXT NOT NULL REFERENCES public.patients(patient_id) ON DELETE CASCADE,
  visit_id TEXT REFERENCES public.patient_visitations(visit_id) ON DELETE SET NULL,
  admission_id TEXT REFERENCES public.inpatient_admissions(admission_id) ON DELETE SET NULL,
  letter_type TEXT NOT NULL CHECK (letter_type IN ('sehat','sakit','kematian','rujukan')),
  letter_number TEXT NOT NULL,
  issued_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  doctor_name TEXT,
  doctor_sip TEXT,
  purpose TEXT,
  diagnosis TEXT,
  rest_days INTEGER,
  rest_start_date DATE,
  rest_end_date DATE,
  referral_destination TEXT,
  referral_department TEXT,
  referral_reason TEXT,
  death_datetime TIMESTAMPTZ,
  cause_of_death TEXT,
  notes TEXT,
  created_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_medical_letters_puskesmas ON public.medical_letters(puskesmas_id);
CREATE INDEX IF NOT EXISTS idx_medical_letters_patient ON public.medical_letters(patient_id);
CREATE INDEX IF NOT EXISTS idx_medical_letters_visit ON public.medical_letters(visit_id);
CREATE INDEX IF NOT EXISTS idx_medical_letters_type ON public.medical_letters(letter_type);

DROP TRIGGER IF EXISTS trg_set_puskesmas_medical_letters ON public.medical_letters;
CREATE TRIGGER trg_set_puskesmas_medical_letters
  BEFORE INSERT ON public.medical_letters
  FOR EACH ROW
  EXECUTE FUNCTION public.set_puskesmas_id_from_user();

ALTER TABLE public.medical_letters ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "medical_letters_select_policy" ON public.medical_letters;
CREATE POLICY "medical_letters_select_policy"
  ON public.medical_letters
  FOR SELECT
  TO authenticated
  USING (
    public.is_super_admin()
    OR puskesmas_id = public.get_user_puskesmas_id()
  );

DROP POLICY IF EXISTS "medical_letters_insert_policy" ON public.medical_letters;
CREATE POLICY "medical_letters_insert_policy"
  ON public.medical_letters
  FOR INSERT
  TO authenticated
  WITH CHECK (
    public.is_super_admin()
    OR puskesmas_id = public.get_user_puskesmas_id()
  );

DROP POLICY IF EXISTS "medical_letters_update_policy" ON public.medical_letters;
CREATE POLICY "medical_letters_update_policy"
  ON public.medical_letters
  FOR UPDATE
  TO authenticated
  USING (
    public.is_super_admin()
    OR puskesmas_id = public.get_user_puskesmas_id()
  )
  WITH CHECK (
    public.is_super_admin()
    OR puskesmas_id = public.get_user_puskesmas_id()
  );

DROP POLICY IF EXISTS "medical_letters_delete_policy" ON public.medical_letters;
CREATE POLICY "medical_letters_delete_policy"
  ON public.medical_letters
  FOR DELETE
  TO authenticated
  USING (
    public.is_super_admin()
    OR puskesmas_id = public.get_user_puskesmas_id()
  );
