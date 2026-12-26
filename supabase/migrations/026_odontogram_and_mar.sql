-- Migration: Odontogram Poli Gigi & MAR (Medication Administration Record) Rawat Inap
-- ====================================================================================

CREATE TABLE IF NOT EXISTS public.patient_odontograms (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  puskesmas_id TEXT NOT NULL REFERENCES public.puskesmas(puskesmas_id) ON DELETE CASCADE DEFAULT public.get_user_puskesmas_id(),
  patient_id TEXT NOT NULL REFERENCES public.patients(patient_id) ON DELETE CASCADE,
  visit_id TEXT REFERENCES public.patient_visitations(visit_id) ON DELETE SET NULL,
  tooth_code TEXT NOT NULL,
  condition TEXT NOT NULL CHECK (condition IN ('sehat','karies','tambal','hilang','sisa_akar','mahkota','lainnya')),
  notes TEXT,
  recorded_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  created_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_patient_odontograms_puskesmas ON public.patient_odontograms(puskesmas_id);
CREATE INDEX IF NOT EXISTS idx_patient_odontograms_patient ON public.patient_odontograms(patient_id);
CREATE INDEX IF NOT EXISTS idx_patient_odontograms_visit ON public.patient_odontograms(visit_id);
CREATE INDEX IF NOT EXISTS idx_patient_odontograms_tooth ON public.patient_odontograms(patient_id, tooth_code);

DROP TRIGGER IF EXISTS trg_set_puskesmas_patient_odontograms ON public.patient_odontograms;
CREATE TRIGGER trg_set_puskesmas_patient_odontograms
  BEFORE INSERT ON public.patient_odontograms
  FOR EACH ROW
  EXECUTE FUNCTION public.set_puskesmas_id_from_user();

ALTER TABLE public.patient_odontograms ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "patient_odontograms_select_policy" ON public.patient_odontograms;
CREATE POLICY "patient_odontograms_select_policy"
  ON public.patient_odontograms
  FOR SELECT
  TO authenticated
  USING (
    public.is_super_admin()
    OR puskesmas_id = public.get_user_puskesmas_id()
  );

DROP POLICY IF EXISTS "patient_odontograms_insert_policy" ON public.patient_odontograms;
CREATE POLICY "patient_odontograms_insert_policy"
  ON public.patient_odontograms
  FOR INSERT
  TO authenticated
  WITH CHECK (
    public.is_super_admin()
    OR puskesmas_id = public.get_user_puskesmas_id()
  );

DROP POLICY IF EXISTS "patient_odontograms_update_policy" ON public.patient_odontograms;
CREATE POLICY "patient_odontograms_update_policy"
  ON public.patient_odontograms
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

-- ====================================================================================
-- MAR (Medication Administration Record) Rawat Inap
-- ====================================================================================

CREATE TABLE IF NOT EXISTS public.inpatient_medication_logs (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  puskesmas_id TEXT NOT NULL REFERENCES public.puskesmas(puskesmas_id) ON DELETE CASCADE DEFAULT public.get_user_puskesmas_id(),
  admission_id TEXT NOT NULL REFERENCES public.inpatient_admissions(admission_id) ON DELETE CASCADE,
  patient_id TEXT NOT NULL REFERENCES public.patients(patient_id) ON DELETE CASCADE,
  drug_name TEXT NOT NULL,
  dosage TEXT,
  route TEXT,
  shift TEXT NOT NULL CHECK (shift IN ('Pagi','Siang','Sore','Malam')),
  status TEXT NOT NULL DEFAULT 'scheduled' CHECK (status IN ('scheduled','given','held','refused')),
  given_at TIMESTAMPTZ,
  given_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  notes TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_inpatient_med_logs_puskesmas ON public.inpatient_medication_logs(puskesmas_id);
CREATE INDEX IF NOT EXISTS idx_inpatient_med_logs_admission ON public.inpatient_medication_logs(admission_id);
CREATE INDEX IF NOT EXISTS idx_inpatient_med_logs_patient ON public.inpatient_medication_logs(patient_id);

DROP TRIGGER IF EXISTS trg_set_puskesmas_inpatient_med_logs ON public.inpatient_medication_logs;
CREATE TRIGGER trg_set_puskesmas_inpatient_med_logs
  BEFORE INSERT ON public.inpatient_medication_logs
  FOR EACH ROW
  EXECUTE FUNCTION public.set_puskesmas_id_from_user();

ALTER TABLE public.inpatient_medication_logs ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "inpatient_medication_logs_select_policy" ON public.inpatient_medication_logs;
CREATE POLICY "inpatient_medication_logs_select_policy"
  ON public.inpatient_medication_logs
  FOR SELECT
  TO authenticated
  USING (
    public.is_super_admin()
    OR puskesmas_id = public.get_user_puskesmas_id()
  );

DROP POLICY IF EXISTS "inpatient_medication_logs_insert_policy" ON public.inpatient_medication_logs;
CREATE POLICY "inpatient_medication_logs_insert_policy"
  ON public.inpatient_medication_logs
  FOR INSERT
  TO authenticated
  WITH CHECK (
    public.is_super_admin()
    OR puskesmas_id = public.get_user_puskesmas_id()
  );

DROP POLICY IF EXISTS "inpatient_medication_logs_update_policy" ON public.inpatient_medication_logs;
CREATE POLICY "inpatient_medication_logs_update_policy"
  ON public.inpatient_medication_logs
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
