-- Migration: Modul UKM Esensial (KIA/KB, Imunisasi, Posyandu/Gizi, P2P)
-- Multi-tenant with puskesmas_id + RLS policies
-- ============================================================================

-- 1. KIA / ANC & KB
CREATE TABLE IF NOT EXISTS public.ukm_kia_anc (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  puskesmas_id TEXT NOT NULL REFERENCES public.puskesmas(puskesmas_id) ON DELETE CASCADE DEFAULT public.get_user_puskesmas_id(),
  patient_id TEXT REFERENCES public.patients(patient_id) ON DELETE SET NULL,
  patient_name TEXT NOT NULL,
  visit_date DATE NOT NULL DEFAULT CURRENT_DATE,
  anc_visit_type TEXT NOT NULL DEFAULT 'K1' CHECK (anc_visit_type IN ('K1', 'K2', 'K3', 'K4', 'K5', 'K6', 'KB')),
  gestational_age_weeks INTEGER,
  tfu_cm NUMERIC(5,2),
  djj_bpm INTEGER,
  blood_pressure TEXT,
  high_risk BOOLEAN NOT NULL DEFAULT false,
  risk_notes TEXT,
  kb_method TEXT,
  notes TEXT,
  created_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_ukm_kia_anc_puskesmas ON public.ukm_kia_anc(puskesmas_id);
CREATE INDEX IF NOT EXISTS idx_ukm_kia_anc_visit_date ON public.ukm_kia_anc(visit_date DESC);

DROP TRIGGER IF EXISTS trg_set_puskesmas_ukm_kia_anc ON public.ukm_kia_anc;
CREATE TRIGGER trg_set_puskesmas_ukm_kia_anc
  BEFORE INSERT ON public.ukm_kia_anc
  FOR EACH ROW
  EXECUTE FUNCTION public.set_puskesmas_id_from_user();

ALTER TABLE public.ukm_kia_anc ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "ukm_kia_anc_select_policy" ON public.ukm_kia_anc;
CREATE POLICY "ukm_kia_anc_select_policy"
  ON public.ukm_kia_anc
  FOR SELECT
  TO authenticated
  USING (
    public.is_super_admin()
    OR puskesmas_id = public.get_user_puskesmas_id()
  );

DROP POLICY IF EXISTS "ukm_kia_anc_insert_policy" ON public.ukm_kia_anc;
CREATE POLICY "ukm_kia_anc_insert_policy"
  ON public.ukm_kia_anc
  FOR INSERT
  TO authenticated
  WITH CHECK (
    public.is_super_admin()
    OR puskesmas_id = public.get_user_puskesmas_id()
  );

DROP POLICY IF EXISTS "ukm_kia_anc_update_policy" ON public.ukm_kia_anc;
CREATE POLICY "ukm_kia_anc_update_policy"
  ON public.ukm_kia_anc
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

-- 2. Imunisasi (IDL)
CREATE TABLE IF NOT EXISTS public.ukm_immunizations (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  puskesmas_id TEXT NOT NULL REFERENCES public.puskesmas(puskesmas_id) ON DELETE CASCADE DEFAULT public.get_user_puskesmas_id(),
  patient_id TEXT REFERENCES public.patients(patient_id) ON DELETE SET NULL,
  child_name TEXT NOT NULL,
  age_months INTEGER,
  immunization_date DATE NOT NULL DEFAULT CURRENT_DATE,
  vaccine_type TEXT NOT NULL CHECK (vaccine_type IN ('HB0', 'BCG', 'Polio', 'DPT-HB-Hib', 'Campak/MR', 'Lainnya')),
  dose_number INTEGER DEFAULT 1,
  batch_number TEXT,
  administration_site TEXT,
  kipi_notes TEXT,
  created_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_ukm_immunizations_puskesmas ON public.ukm_immunizations(puskesmas_id);
CREATE INDEX IF NOT EXISTS idx_ukm_immunizations_date ON public.ukm_immunizations(immunization_date DESC);

DROP TRIGGER IF EXISTS trg_set_puskesmas_ukm_immunizations ON public.ukm_immunizations;
CREATE TRIGGER trg_set_puskesmas_ukm_immunizations
  BEFORE INSERT ON public.ukm_immunizations
  FOR EACH ROW
  EXECUTE FUNCTION public.set_puskesmas_id_from_user();

ALTER TABLE public.ukm_immunizations ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "ukm_immunizations_select_policy" ON public.ukm_immunizations;
CREATE POLICY "ukm_immunizations_select_policy"
  ON public.ukm_immunizations
  FOR SELECT
  TO authenticated
  USING (
    public.is_super_admin()
    OR puskesmas_id = public.get_user_puskesmas_id()
  );

DROP POLICY IF EXISTS "ukm_immunizations_insert_policy" ON public.ukm_immunizations;
CREATE POLICY "ukm_immunizations_insert_policy"
  ON public.ukm_immunizations
  FOR INSERT
  TO authenticated
  WITH CHECK (
    public.is_super_admin()
    OR puskesmas_id = public.get_user_puskesmas_id()
  );

DROP POLICY IF EXISTS "ukm_immunizations_update_policy" ON public.ukm_immunizations;
CREATE POLICY "ukm_immunizations_update_policy"
  ON public.ukm_immunizations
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

-- 3. Posyandu & Gizi / Stunting
CREATE TABLE IF NOT EXISTS public.ukm_nutrition_posyandu (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  puskesmas_id TEXT NOT NULL REFERENCES public.puskesmas(puskesmas_id) ON DELETE CASCADE DEFAULT public.get_user_puskesmas_id(),
  patient_id TEXT REFERENCES public.patients(patient_id) ON DELETE SET NULL,
  child_name TEXT NOT NULL,
  posyandu_name TEXT,
  measurement_date DATE NOT NULL DEFAULT CURRENT_DATE,
  age_months INTEGER,
  weight_kg NUMERIC(5,2) NOT NULL,
  height_cm NUMERIC(5,2) NOT NULL,
  lila_cm NUMERIC(4,1),
  bmi NUMERIC(5,2),
  nutrition_status TEXT NOT NULL,
  pmt_given BOOLEAN NOT NULL DEFAULT false,
  vit_a_given BOOLEAN NOT NULL DEFAULT false,
  notes TEXT,
  created_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_ukm_nutrition_posyandu_puskesmas ON public.ukm_nutrition_posyandu(puskesmas_id);
CREATE INDEX IF NOT EXISTS idx_ukm_nutrition_posyandu_date ON public.ukm_nutrition_posyandu(measurement_date DESC);

DROP TRIGGER IF EXISTS trg_set_puskesmas_ukm_nutrition_posyandu ON public.ukm_nutrition_posyandu;
CREATE TRIGGER trg_set_puskesmas_ukm_nutrition_posyandu
  BEFORE INSERT ON public.ukm_nutrition_posyandu
  FOR EACH ROW
  EXECUTE FUNCTION public.set_puskesmas_id_from_user();

ALTER TABLE public.ukm_nutrition_posyandu ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "ukm_nutrition_posyandu_select_policy" ON public.ukm_nutrition_posyandu;
CREATE POLICY "ukm_nutrition_posyandu_select_policy"
  ON public.ukm_nutrition_posyandu
  FOR SELECT
  TO authenticated
  USING (
    public.is_super_admin()
    OR puskesmas_id = public.get_user_puskesmas_id()
  );

DROP POLICY IF EXISTS "ukm_nutrition_posyandu_insert_policy" ON public.ukm_nutrition_posyandu;
CREATE POLICY "ukm_nutrition_posyandu_insert_policy"
  ON public.ukm_nutrition_posyandu
  FOR INSERT
  TO authenticated
  WITH CHECK (
    public.is_super_admin()
    OR puskesmas_id = public.get_user_puskesmas_id()
  );

DROP POLICY IF EXISTS "ukm_nutrition_posyandu_update_policy" ON public.ukm_nutrition_posyandu;
CREATE POLICY "ukm_nutrition_posyandu_update_policy"
  ON public.ukm_nutrition_posyandu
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

-- 4. P2P & Surveilans Penyakit Menular
CREATE TABLE IF NOT EXISTS public.ukm_p2p_surveillance (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  puskesmas_id TEXT NOT NULL REFERENCES public.puskesmas(puskesmas_id) ON DELETE CASCADE DEFAULT public.get_user_puskesmas_id(),
  patient_id TEXT REFERENCES public.patients(patient_id) ON DELETE SET NULL,
  patient_name TEXT NOT NULL,
  report_date DATE NOT NULL DEFAULT CURRENT_DATE,
  disease_type TEXT NOT NULL CHECK (disease_type IN ('TB', 'DBD', 'Diare', 'ISPA', 'Malaria', 'Lainnya')),
  village_area TEXT,
  case_status TEXT NOT NULL DEFAULT 'Suspek' CHECK (case_status IN ('Suspek', 'Probable', 'Konfirmasi', 'Sembuh', 'Meninggal')),
  klb_status BOOLEAN NOT NULL DEFAULT false,
  action_taken TEXT,
  notes TEXT,
  created_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_ukm_p2p_surveillance_puskesmas ON public.ukm_p2p_surveillance(puskesmas_id);
CREATE INDEX IF NOT EXISTS idx_ukm_p2p_surveillance_date ON public.ukm_p2p_surveillance(report_date DESC);

DROP TRIGGER IF EXISTS trg_set_puskesmas_ukm_p2p_surveillance ON public.ukm_p2p_surveillance;
CREATE TRIGGER trg_set_puskesmas_ukm_p2p_surveillance
  BEFORE INSERT ON public.ukm_p2p_surveillance
  FOR EACH ROW
  EXECUTE FUNCTION public.set_puskesmas_id_from_user();

ALTER TABLE public.ukm_p2p_surveillance ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "ukm_p2p_surveillance_select_policy" ON public.ukm_p2p_surveillance;
CREATE POLICY "ukm_p2p_surveillance_select_policy"
  ON public.ukm_p2p_surveillance
  FOR SELECT
  TO authenticated
  USING (
    public.is_super_admin()
    OR puskesmas_id = public.get_user_puskesmas_id()
  );

DROP POLICY IF EXISTS "ukm_p2p_surveillance_insert_policy" ON public.ukm_p2p_surveillance;
CREATE POLICY "ukm_p2p_surveillance_insert_policy"
  ON public.ukm_p2p_surveillance
  FOR INSERT
  TO authenticated
  WITH CHECK (
    public.is_super_admin()
    OR puskesmas_id = public.get_user_puskesmas_id()
  );

DROP POLICY IF EXISTS "ukm_p2p_surveillance_update_policy" ON public.ukm_p2p_surveillance;
CREATE POLICY "ukm_p2p_surveillance_update_policy"
  ON public.ukm_p2p_surveillance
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
