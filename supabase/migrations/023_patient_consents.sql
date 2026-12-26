-- Migration: Patient Consents (General Consent & Informed Consent - Permenkes 24/2022)
-- ====================================================================================

CREATE TABLE IF NOT EXISTS public.patient_consents (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  puskesmas_id TEXT NOT NULL REFERENCES public.puskesmas(puskesmas_id) ON DELETE CASCADE DEFAULT public.get_user_puskesmas_id(),
  patient_id TEXT NOT NULL REFERENCES public.patients(patient_id) ON DELETE CASCADE,
  visit_id TEXT REFERENCES public.patient_visitations(visit_id) ON DELETE SET NULL,
  consent_type TEXT NOT NULL CHECK (consent_type IN ('general','informed_accept','informed_refuse')),
  procedure_name TEXT,
  signer_name TEXT NOT NULL,
  signer_relation TEXT NOT NULL DEFAULT 'Pasien Sendiri',
  witness_name TEXT,
  notes TEXT,
  signed_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  created_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_patient_consents_puskesmas ON public.patient_consents(puskesmas_id);
CREATE INDEX IF NOT EXISTS idx_patient_consents_patient ON public.patient_consents(patient_id);
CREATE INDEX IF NOT EXISTS idx_patient_consents_visit ON public.patient_consents(visit_id);

DROP TRIGGER IF EXISTS trg_set_puskesmas_patient_consents ON public.patient_consents;
CREATE TRIGGER trg_set_puskesmas_patient_consents
  BEFORE INSERT ON public.patient_consents
  FOR EACH ROW
  EXECUTE FUNCTION public.set_puskesmas_id_from_user();

ALTER TABLE public.patient_consents ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "patient_consents_select_policy" ON public.patient_consents;
CREATE POLICY "patient_consents_select_policy"
  ON public.patient_consents
  FOR SELECT
  TO authenticated
  USING (
    public.is_super_admin()
    OR puskesmas_id = public.get_user_puskesmas_id()
  );

DROP POLICY IF EXISTS "patient_consents_insert_policy" ON public.patient_consents;
CREATE POLICY "patient_consents_insert_policy"
  ON public.patient_consents
  FOR INSERT
  TO authenticated
  WITH CHECK (
    public.is_super_admin()
    OR puskesmas_id = public.get_user_puskesmas_id()
  );
