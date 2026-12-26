-- Migration: RBAC Clinical Privacy RLS Policies
-- ==============================================
-- Restricts SELECT on clinical records (assessments, cppt, patient_diagnoses, lab_analysis)
-- to clinical and admin roles within the user's puskesmas_id (or super_admin),
-- preventing non-clinical roles such as kasir and registrasi from reading clinical notes.

-- Assessments
DROP POLICY IF EXISTS "assessments_select" ON public.assessments;
CREATE POLICY "assessments_select" ON public.assessments FOR SELECT
  USING (
    public.is_super_admin()
    OR (
      public.get_user_role() IN ('super_admin', 'admin', 'dokter', 'perawat', 'bidan', 'apoteker', 'lab_teknis', 'radiologi')
      AND puskesmas_id = public.get_user_puskesmas_id()
    )
  );

-- CPPT (Catatan Perkembangan Pasien Terintegrasi)
DROP POLICY IF EXISTS "cppt_select" ON public.cppt;
CREATE POLICY "cppt_select" ON public.cppt FOR SELECT
  USING (
    public.is_super_admin()
    OR (
      public.get_user_role() IN ('super_admin', 'admin', 'dokter', 'perawat', 'bidan', 'apoteker', 'lab_teknis', 'radiologi')
      AND puskesmas_id = public.get_user_puskesmas_id()
    )
  );

-- Patient Diagnoses
DROP POLICY IF EXISTS "diagnoses_select" ON public.patient_diagnoses;
DROP POLICY IF EXISTS "patient_diagnoses_select" ON public.patient_diagnoses;
CREATE POLICY "patient_diagnoses_select" ON public.patient_diagnoses FOR SELECT
  USING (
    public.is_super_admin()
    OR (
      public.get_user_role() IN ('super_admin', 'admin', 'dokter', 'perawat', 'bidan', 'apoteker', 'lab_teknis', 'radiologi')
      AND puskesmas_id = public.get_user_puskesmas_id()
    )
  );

-- Lab Analysis
DROP POLICY IF EXISTS "lab_analysis_select" ON public.lab_analysis;
CREATE POLICY "lab_analysis_select" ON public.lab_analysis FOR SELECT
  USING (
    public.is_super_admin()
    OR (
      public.get_user_role() IN ('super_admin', 'admin', 'dokter', 'perawat', 'bidan', 'apoteker', 'lab_teknis', 'radiologi')
      AND puskesmas_id = public.get_user_puskesmas_id()
    )
  );
