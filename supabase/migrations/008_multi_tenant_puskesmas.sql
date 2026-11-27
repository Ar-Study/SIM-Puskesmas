-- Migration: Multi-Tenant Puskesmas Architecture
-- =============================================
-- Setiap Puskesmas memiliki data terpisah (isolated via puskesmas_id + RLS).
-- Data global (dipakai bersama): diagnoses (ICD-10), payors, lab_test_catalog, bpjs_references.
-- Role hirarki:
--   - super_admin : dapat mengelola semua Puskesmas & membuat akun Admin/Staff untuk Puskesmas mana saja
--   - admin       : Admin Puskesmas, dapat mengelola master data & membuat akun Staff di Puskesmasnya sendiri
--   - staff       : registrasi, dokter, perawat, apoteker, lab_teknis, kasir, bidan (terisolasi di Puskesmasnya)

CREATE EXTENSION IF NOT EXISTS "pgcrypto";

-- ============================================
-- 1. TABEL PUSKESMAS (TENANT)
-- ============================================
CREATE TABLE IF NOT EXISTS public.puskesmas (
  puskesmas_id TEXT PRIMARY KEY DEFAULT ('PKM-' || upper(substr(md5(random()::text), 1, 6))),
  code TEXT UNIQUE,
  name TEXT NOT NULL,
  address TEXT,
  district TEXT,
  city TEXT,
  province TEXT,
  phone TEXT,
  email TEXT,
  head_of_puskesmas TEXT,
  is_active BOOLEAN DEFAULT true,
  created_at TIMESTAMPTZ DEFAULT now(),
  updated_at TIMESTAMPTZ DEFAULT now()
);

-- Default Puskesmas untuk migrasi data eksisting
INSERT INTO public.puskesmas (puskesmas_id, code, name, address, is_active)
VALUES ('PKM-DEFAULT', 'PKM-001', 'Puskesmas Utama', 'Puskesmas Default', true)
ON CONFLICT (puskesmas_id) DO NOTHING;

-- ============================================
-- 2. UPDATE PROFILES (ROLE super_admin + puskesmas_id)
-- ============================================
ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS puskesmas_id TEXT REFERENCES public.puskesmas(puskesmas_id) ON DELETE SET NULL;

-- Drop old role check constraint (handle any auto-generated constraint name)
DO $$
DECLARE
  r RECORD;
BEGIN
  FOR r IN
    SELECT conname
    FROM pg_constraint
    WHERE conrelid = 'public.profiles'::regclass
      AND contype = 'c'
      AND pg_get_constraintdef(oid) LIKE '%role%'
  LOOP
    EXECUTE format('ALTER TABLE public.profiles DROP CONSTRAINT IF EXISTS %I', r.conname);
  END LOOP;
END $$;

ALTER TABLE public.profiles
  ADD CONSTRAINT profiles_role_check
  CHECK (role IN ('super_admin','admin','registrasi','dokter','perawat','apoteker','lab_teknis','kasir','bidan'));

-- Backfill profiles eksisting ke PKM-DEFAULT (kecuali super_admin)
UPDATE public.profiles
SET puskesmas_id = 'PKM-DEFAULT'
WHERE puskesmas_id IS NULL AND role <> 'super_admin';

-- Sinkronkan email dari auth.users jika masih NULL
UPDATE public.profiles p
SET email = u.email
FROM auth.users u
WHERE p.id = u.id AND (p.email IS NULL OR p.email = '');

CREATE INDEX IF NOT EXISTS idx_profiles_puskesmas ON public.profiles(puskesmas_id);

-- ============================================
-- 3. HELPER FUNCTIONS (SECURITY DEFINER)
-- ============================================
CREATE OR REPLACE FUNCTION public.get_user_role()
RETURNS TEXT AS $$
  SELECT role FROM public.profiles WHERE id = auth.uid();
$$ LANGUAGE sql SECURITY DEFINER STABLE;

CREATE OR REPLACE FUNCTION public.get_user_puskesmas_id()
RETURNS TEXT AS $$
  SELECT puskesmas_id FROM public.profiles WHERE id = auth.uid();
$$ LANGUAGE sql SECURITY DEFINER STABLE;

CREATE OR REPLACE FUNCTION public.is_super_admin()
RETURNS BOOLEAN AS $$
  SELECT COALESCE((SELECT role = 'super_admin' FROM public.profiles WHERE id = auth.uid()), false);
$$ LANGUAGE sql SECURITY DEFINER STABLE;

CREATE OR REPLACE FUNCTION public.is_admin()
RETURNS BOOLEAN AS $$
  SELECT COALESCE((SELECT role IN ('super_admin', 'admin') FROM public.profiles WHERE id = auth.uid()), false);
$$ LANGUAGE sql SECURITY DEFINER STABLE;

-- Trigger function: otomatis isi puskesmas_id dari user yang login saat INSERT
CREATE OR REPLACE FUNCTION public.set_puskesmas_id_from_user()
RETURNS TRIGGER AS $$
BEGIN
  IF NEW.puskesmas_id IS NULL THEN
    NEW.puskesmas_id := public.get_user_puskesmas_id();
  END IF;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- ============================================
-- 4. TAMBAHKAN puskesmas_id KE SEMUA TABEL TENANT
-- ============================================
DO $$
DECLARE
  tbl TEXT;
  tenant_tables TEXT[] := ARRAY[
    'clinics',
    'employees',
    'tariffs',
    'drugs',
    'drug_stock_logs',
    'patients',
    'patient_visitations',
    'queue_numbers',
    'assessments',
    'cppt',
    'patient_diagnoses',
    'lab_orders',
    'lab_analysis',
    'prescriptions',
    'prescription_items',
    'treatment_bills',
    'billing_invoices',
    'inpatient_rooms',
    'inpatient_beds',
    'inpatient_admissions',
    'nursing_care_plans',
    'vital_sign_observations',
    'satusehat_tokens',
    'integrasi_satusehat',
    'audit_logs'
  ];
BEGIN
  FOREACH tbl IN ARRAY tenant_tables
  LOOP
    IF to_regclass('public.' || tbl) IS NOT NULL THEN
      EXECUTE format(
        'ALTER TABLE public.%I ADD COLUMN IF NOT EXISTS puskesmas_id TEXT REFERENCES public.puskesmas(puskesmas_id) ON DELETE CASCADE DEFAULT public.get_user_puskesmas_id()',
        tbl
      );
      EXECUTE format(
        'UPDATE public.%I SET puskesmas_id = ''PKM-DEFAULT'' WHERE puskesmas_id IS NULL',
        tbl
      );
      EXECUTE format(
        'CREATE INDEX IF NOT EXISTS %I ON public.%I(puskesmas_id)',
        'idx_' || tbl || '_puskesmas',
        tbl
      );
      EXECUTE format('DROP TRIGGER IF EXISTS trg_set_puskesmas_%I ON public.%I', tbl, tbl);
      EXECUTE format(
        'CREATE TRIGGER trg_set_puskesmas_%I BEFORE INSERT ON public.%I FOR EACH ROW EXECUTE FUNCTION public.set_puskesmas_id_from_user()',
        tbl, tbl
      );
    END IF;
  END LOOP;
END $$;

-- ============================================
-- 5. PERBAIKI UNIQUE CONSTRAINT patients.no_rm (PER PUSKESMAS)
-- ============================================
ALTER TABLE public.patients DROP CONSTRAINT IF EXISTS patients_no_rm_key;
ALTER TABLE public.patients DROP CONSTRAINT IF EXISTS patients_no_rm_unique;
DROP INDEX IF EXISTS public.patients_no_rm_puskesmas_unique;
CREATE UNIQUE INDEX patients_no_rm_puskesmas_unique
  ON public.patients (puskesmas_id, no_rm)
  WHERE no_rm IS NOT NULL;

-- ============================================
-- 6. UPDATE TRIGGER AUTO-CREATE PROFILE ON SIGNUP
-- ============================================
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS TRIGGER AS $$
DECLARE
  v_role TEXT;
  v_pkm TEXT;
BEGIN
  v_role := COALESCE(NEW.raw_user_meta_data->>'role', 'registrasi');
  IF v_role NOT IN ('super_admin','admin','registrasi','dokter','perawat','apoteker','lab_teknis','kasir','bidan') THEN
    v_role := 'registrasi';
  END IF;

  v_pkm := NULLIF(NEW.raw_user_meta_data->>'puskesmas_id', '');

  INSERT INTO public.profiles (id, full_name, email, phone, role, puskesmas_id, is_active)
  VALUES (
    NEW.id,
    COALESCE(NULLIF(NEW.raw_user_meta_data->>'full_name', ''), split_part(NEW.email, '@', 1)),
    NEW.email,
    NULLIF(NEW.raw_user_meta_data->>'phone', ''),
    v_role,
    CASE WHEN v_role = 'super_admin' THEN v_pkm ELSE COALESCE(v_pkm, 'PKM-DEFAULT') END,
    true
  )
  ON CONFLICT (id) DO NOTHING;

  RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW
  EXECUTE FUNCTION public.handle_new_user();

-- ============================================
-- 7. ENABLE RLS & RESET POLICIES (ISOLASI PER PUSKESMAS)
-- ============================================
ALTER TABLE public.puskesmas ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.clinics ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.employees ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.tariffs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.payors ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.diagnoses ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.lab_test_catalog ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.drugs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.drug_stock_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.patients ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.patient_visitations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.queue_numbers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.assessments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.cppt ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.patient_diagnoses ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.lab_orders ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.lab_analysis ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.prescriptions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.prescription_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.treatment_bills ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.billing_invoices ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.inpatient_rooms ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.inpatient_beds ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.inpatient_admissions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.nursing_care_plans ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.vital_sign_observations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.satusehat_tokens ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.integrasi_satusehat ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.bpjs_references ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.audit_logs ENABLE ROW LEVEL SECURITY;

-- Drop semua policy lama pada tabel terkait agar bersih & idempotent
DO $$
DECLARE
  pol RECORD;
BEGIN
  FOR pol IN
    SELECT schemaname, tablename, policyname
    FROM pg_policies
    WHERE schemaname = 'public'
      AND tablename IN (
        'puskesmas','profiles','clinics','employees','tariffs','payors','diagnoses',
        'lab_test_catalog','drugs','drug_stock_logs','patients','patient_visitations',
        'queue_numbers','assessments','cppt','patient_diagnoses','lab_orders','lab_analysis',
        'prescriptions','prescription_items','treatment_bills','billing_invoices',
        'inpatient_rooms','inpatient_beds','inpatient_admissions','nursing_care_plans',
        'vital_sign_observations','satusehat_tokens','integrasi_satusehat','bpjs_references','audit_logs'
      )
  LOOP
    EXECUTE format('DROP POLICY IF EXISTS %I ON %I.%I', pol.policyname, pol.schemaname, pol.tablename);
  END LOOP;
END $$;

-- ---- PUSKESMAS ----
CREATE POLICY "puskesmas_select" ON public.puskesmas FOR SELECT
  USING (public.is_super_admin() OR puskesmas_id = public.get_user_puskesmas_id());
CREATE POLICY "puskesmas_insert" ON public.puskesmas FOR INSERT
  WITH CHECK (public.is_super_admin());
CREATE POLICY "puskesmas_update" ON public.puskesmas FOR UPDATE
  USING (public.is_super_admin() OR (public.get_user_role() = 'admin' AND puskesmas_id = public.get_user_puskesmas_id()));
CREATE POLICY "puskesmas_delete" ON public.puskesmas FOR DELETE
  USING (public.is_super_admin());

-- ---- PROFILES ----
CREATE POLICY "profiles_select" ON public.profiles FOR SELECT
  USING (
    public.is_super_admin()
    OR id = auth.uid()
    OR puskesmas_id = public.get_user_puskesmas_id()
  );
CREATE POLICY "profiles_insert" ON public.profiles FOR INSERT
  WITH CHECK (
    public.is_super_admin()
    OR id = auth.uid()
    OR (public.get_user_role() = 'admin' AND puskesmas_id = public.get_user_puskesmas_id() AND role <> 'super_admin')
  );
CREATE POLICY "profiles_update" ON public.profiles FOR UPDATE
  USING (
    public.is_super_admin()
    OR id = auth.uid()
    OR (public.get_user_role() = 'admin' AND puskesmas_id = public.get_user_puskesmas_id() AND role <> 'super_admin')
  )
  WITH CHECK (
    public.is_super_admin()
    OR id = auth.uid()
    OR (public.get_user_role() = 'admin' AND puskesmas_id = public.get_user_puskesmas_id() AND role <> 'super_admin')
  );
CREATE POLICY "profiles_delete" ON public.profiles FOR DELETE
  USING (public.is_super_admin());

-- ---- GLOBAL TABLES (Shared across all Puskesmas) ----
-- Diagnoses (ICD-10)
CREATE POLICY "diagnoses_global_select" ON public.diagnoses FOR SELECT
  USING (auth.role() = 'authenticated');
CREATE POLICY "diagnoses_global_insert" ON public.diagnoses FOR INSERT
  WITH CHECK (public.is_admin());
CREATE POLICY "diagnoses_global_update" ON public.diagnoses FOR UPDATE
  USING (public.is_admin());
CREATE POLICY "diagnoses_global_delete" ON public.diagnoses FOR DELETE
  USING (public.is_super_admin());

-- Payors
CREATE POLICY "payors_global_select" ON public.payors FOR SELECT
  USING (auth.role() = 'authenticated');
CREATE POLICY "payors_global_manage" ON public.payors FOR ALL
  USING (public.is_super_admin()) WITH CHECK (public.is_super_admin());

-- Lab Test Catalog
CREATE POLICY "lab_catalog_global_select" ON public.lab_test_catalog FOR SELECT
  USING (auth.role() = 'authenticated');
CREATE POLICY "lab_catalog_global_manage" ON public.lab_test_catalog FOR ALL
  USING (public.is_admin()) WITH CHECK (public.is_admin());

-- BPJS References
CREATE POLICY "bpjs_ref_global_select" ON public.bpjs_references FOR SELECT
  USING (auth.role() = 'authenticated');
CREATE POLICY "bpjs_ref_global_manage" ON public.bpjs_references FOR ALL
  USING (public.is_super_admin()) WITH CHECK (public.is_super_admin());

-- ---- TENANT-SCOPED MASTER DATA ----
-- Clinics (Poli)
CREATE POLICY "clinics_select" ON public.clinics FOR SELECT
  USING (public.is_super_admin() OR puskesmas_id = public.get_user_puskesmas_id());
CREATE POLICY "clinics_insert" ON public.clinics FOR INSERT
  WITH CHECK (public.is_super_admin() OR (public.get_user_role() = 'admin' AND puskesmas_id = public.get_user_puskesmas_id()));
CREATE POLICY "clinics_update" ON public.clinics FOR UPDATE
  USING (public.is_super_admin() OR (public.get_user_role() = 'admin' AND puskesmas_id = public.get_user_puskesmas_id()));
CREATE POLICY "clinics_delete" ON public.clinics FOR DELETE
  USING (public.is_super_admin() OR (public.get_user_role() = 'admin' AND puskesmas_id = public.get_user_puskesmas_id()));

-- Employees (Dokter/Staff)
CREATE POLICY "employees_select" ON public.employees FOR SELECT
  USING (public.is_super_admin() OR puskesmas_id = public.get_user_puskesmas_id());
CREATE POLICY "employees_insert" ON public.employees FOR INSERT
  WITH CHECK (public.is_super_admin() OR (public.get_user_role() = 'admin' AND puskesmas_id = public.get_user_puskesmas_id()));
CREATE POLICY "employees_update" ON public.employees FOR UPDATE
  USING (public.is_super_admin() OR (public.get_user_role() = 'admin' AND puskesmas_id = public.get_user_puskesmas_id()));
CREATE POLICY "employees_delete" ON public.employees FOR DELETE
  USING (public.is_super_admin() OR (public.get_user_role() = 'admin' AND puskesmas_id = public.get_user_puskesmas_id()));

-- Tariffs
CREATE POLICY "tariffs_select" ON public.tariffs FOR SELECT
  USING (public.is_super_admin() OR puskesmas_id = public.get_user_puskesmas_id());
CREATE POLICY "tariffs_insert" ON public.tariffs FOR INSERT
  WITH CHECK (public.is_super_admin() OR (public.get_user_role() = 'admin' AND puskesmas_id = public.get_user_puskesmas_id()));
CREATE POLICY "tariffs_update" ON public.tariffs FOR UPDATE
  USING (public.is_super_admin() OR (public.get_user_role() = 'admin' AND puskesmas_id = public.get_user_puskesmas_id()));
CREATE POLICY "tariffs_delete" ON public.tariffs FOR DELETE
  USING (public.is_super_admin() OR (public.get_user_role() = 'admin' AND puskesmas_id = public.get_user_puskesmas_id()));

-- Drugs
CREATE POLICY "drugs_select" ON public.drugs FOR SELECT
  USING (public.is_super_admin() OR puskesmas_id = public.get_user_puskesmas_id());
CREATE POLICY "drugs_insert" ON public.drugs FOR INSERT
  WITH CHECK (public.is_super_admin() OR (public.get_user_role() IN ('admin','apoteker') AND puskesmas_id = public.get_user_puskesmas_id()));
CREATE POLICY "drugs_update" ON public.drugs FOR UPDATE
  USING (public.is_super_admin() OR (public.get_user_role() IN ('admin','apoteker') AND puskesmas_id = public.get_user_puskesmas_id()));
CREATE POLICY "drugs_delete" ON public.drugs FOR DELETE
  USING (public.is_super_admin() OR (public.get_user_role() = 'admin' AND puskesmas_id = public.get_user_puskesmas_id()));

-- Drug Stock Logs
CREATE POLICY "stock_logs_select" ON public.drug_stock_logs FOR SELECT
  USING (public.is_super_admin() OR puskesmas_id = public.get_user_puskesmas_id());
CREATE POLICY "stock_logs_insert" ON public.drug_stock_logs FOR INSERT
  WITH CHECK (public.is_super_admin() OR (public.get_user_role() IN ('admin','apoteker') AND puskesmas_id = public.get_user_puskesmas_id()));

-- ---- TENANT-SCOPED OPERATIONAL TABLES ----
-- Patients
CREATE POLICY "patients_select" ON public.patients FOR SELECT
  USING (public.is_super_admin() OR puskesmas_id = public.get_user_puskesmas_id());
CREATE POLICY "patients_insert" ON public.patients FOR INSERT
  WITH CHECK (public.is_super_admin() OR (public.get_user_role() IN ('admin','registrasi') AND puskesmas_id = public.get_user_puskesmas_id()));
CREATE POLICY "patients_update" ON public.patients FOR UPDATE
  USING (public.is_super_admin() OR (public.get_user_role() IN ('admin','registrasi') AND puskesmas_id = public.get_user_puskesmas_id()));
CREATE POLICY "patients_delete" ON public.patients FOR DELETE
  USING (public.is_super_admin() OR (public.get_user_role() = 'admin' AND puskesmas_id = public.get_user_puskesmas_id()));

-- Patient Visitations
CREATE POLICY "visitations_select" ON public.patient_visitations FOR SELECT
  USING (public.is_super_admin() OR puskesmas_id = public.get_user_puskesmas_id());
CREATE POLICY "visitations_insert" ON public.patient_visitations FOR INSERT
  WITH CHECK (public.is_super_admin() OR (public.get_user_role() IN ('admin','registrasi') AND puskesmas_id = public.get_user_puskesmas_id()));
CREATE POLICY "visitations_update" ON public.patient_visitations FOR UPDATE
  USING (public.is_super_admin() OR (public.get_user_role() IN ('admin','registrasi','dokter','perawat','apoteker','kasir','bidan') AND puskesmas_id = public.get_user_puskesmas_id()));
CREATE POLICY "visitations_delete" ON public.patient_visitations FOR DELETE
  USING (public.is_super_admin() OR (public.get_user_role() = 'admin' AND puskesmas_id = public.get_user_puskesmas_id()));

-- Queue Numbers
CREATE POLICY "queue_select" ON public.queue_numbers FOR SELECT
  USING (public.is_super_admin() OR puskesmas_id = public.get_user_puskesmas_id());
CREATE POLICY "queue_insert" ON public.queue_numbers FOR INSERT
  WITH CHECK (public.is_super_admin() OR (public.get_user_role() IN ('admin','registrasi') AND puskesmas_id = public.get_user_puskesmas_id()));
CREATE POLICY "queue_update" ON public.queue_numbers FOR UPDATE
  USING (public.is_super_admin() OR (public.get_user_role() IN ('admin','registrasi','dokter','perawat') AND puskesmas_id = public.get_user_puskesmas_id()));

-- Assessments
CREATE POLICY "assessments_select" ON public.assessments FOR SELECT
  USING (public.is_super_admin() OR puskesmas_id = public.get_user_puskesmas_id());
CREATE POLICY "assessments_insert" ON public.assessments FOR INSERT
  WITH CHECK (public.is_super_admin() OR (public.get_user_role() IN ('admin','dokter','perawat','bidan') AND puskesmas_id = public.get_user_puskesmas_id()));
CREATE POLICY "assessments_update" ON public.assessments FOR UPDATE
  USING (public.is_super_admin() OR (public.get_user_role() IN ('admin','dokter','perawat','bidan') AND puskesmas_id = public.get_user_puskesmas_id()));

-- CPPT
CREATE POLICY "cppt_select" ON public.cppt FOR SELECT
  USING (public.is_super_admin() OR puskesmas_id = public.get_user_puskesmas_id());
CREATE POLICY "cppt_insert" ON public.cppt FOR INSERT
  WITH CHECK (public.is_super_admin() OR (public.get_user_role() IN ('admin','dokter','perawat','bidan') AND puskesmas_id = public.get_user_puskesmas_id()));
CREATE POLICY "cppt_update" ON public.cppt FOR UPDATE
  USING (public.is_super_admin() OR (public.get_user_role() IN ('admin','dokter','perawat','bidan') AND puskesmas_id = public.get_user_puskesmas_id()));

-- Patient Diagnoses
CREATE POLICY "patient_diagnoses_select" ON public.patient_diagnoses FOR SELECT
  USING (public.is_super_admin() OR puskesmas_id = public.get_user_puskesmas_id());
CREATE POLICY "patient_diagnoses_insert" ON public.patient_diagnoses FOR INSERT
  WITH CHECK (public.is_super_admin() OR (public.get_user_role() IN ('admin','dokter','perawat','bidan') AND puskesmas_id = public.get_user_puskesmas_id()));
CREATE POLICY "patient_diagnoses_delete" ON public.patient_diagnoses FOR DELETE
  USING (public.is_super_admin() OR (public.get_user_role() IN ('admin','dokter') AND puskesmas_id = public.get_user_puskesmas_id()));

-- Lab Orders
CREATE POLICY "lab_orders_select" ON public.lab_orders FOR SELECT
  USING (public.is_super_admin() OR puskesmas_id = public.get_user_puskesmas_id());
CREATE POLICY "lab_orders_insert" ON public.lab_orders FOR INSERT
  WITH CHECK (public.is_super_admin() OR (public.get_user_role() IN ('admin','dokter','perawat','bidan') AND puskesmas_id = public.get_user_puskesmas_id()));
CREATE POLICY "lab_orders_update" ON public.lab_orders FOR UPDATE
  USING (public.is_super_admin() OR (public.get_user_role() IN ('admin','dokter','lab_teknis') AND puskesmas_id = public.get_user_puskesmas_id()));

-- Lab Analysis
CREATE POLICY "lab_analysis_select" ON public.lab_analysis FOR SELECT
  USING (public.is_super_admin() OR puskesmas_id = public.get_user_puskesmas_id());
CREATE POLICY "lab_analysis_insert" ON public.lab_analysis FOR INSERT
  WITH CHECK (public.is_super_admin() OR (public.get_user_role() IN ('admin','lab_teknis') AND puskesmas_id = public.get_user_puskesmas_id()));
CREATE POLICY "lab_analysis_update" ON public.lab_analysis FOR UPDATE
  USING (public.is_super_admin() OR (public.get_user_role() IN ('admin','lab_teknis') AND puskesmas_id = public.get_user_puskesmas_id()));

-- Prescriptions
CREATE POLICY "prescriptions_select" ON public.prescriptions FOR SELECT
  USING (public.is_super_admin() OR puskesmas_id = public.get_user_puskesmas_id());
CREATE POLICY "prescriptions_insert" ON public.prescriptions FOR INSERT
  WITH CHECK (public.is_super_admin() OR (public.get_user_role() IN ('admin','dokter','perawat','bidan') AND puskesmas_id = public.get_user_puskesmas_id()));
CREATE POLICY "prescriptions_update" ON public.prescriptions FOR UPDATE
  USING (public.is_super_admin() OR (public.get_user_role() IN ('admin','apoteker') AND puskesmas_id = public.get_user_puskesmas_id()));

-- Prescription Items
CREATE POLICY "prescription_items_select" ON public.prescription_items FOR SELECT
  USING (public.is_super_admin() OR puskesmas_id = public.get_user_puskesmas_id());
CREATE POLICY "prescription_items_insert" ON public.prescription_items FOR INSERT
  WITH CHECK (public.is_super_admin() OR (public.get_user_role() IN ('admin','dokter','perawat','bidan') AND puskesmas_id = public.get_user_puskesmas_id()));
CREATE POLICY "prescription_items_update" ON public.prescription_items FOR UPDATE
  USING (public.is_super_admin() OR (public.get_user_role() IN ('admin','apoteker') AND puskesmas_id = public.get_user_puskesmas_id()));

-- Treatment Bills
CREATE POLICY "bills_select" ON public.treatment_bills FOR SELECT
  USING (public.is_super_admin() OR puskesmas_id = public.get_user_puskesmas_id());
CREATE POLICY "bills_insert" ON public.treatment_bills FOR INSERT
  WITH CHECK (public.is_super_admin() OR (public.get_user_role() IN ('admin','dokter','kasir') AND puskesmas_id = public.get_user_puskesmas_id()));
CREATE POLICY "bills_delete" ON public.treatment_bills FOR DELETE
  USING (public.is_super_admin() OR (public.get_user_role() IN ('admin','kasir') AND puskesmas_id = public.get_user_puskesmas_id()));

-- Billing Invoices
CREATE POLICY "invoices_select" ON public.billing_invoices FOR SELECT
  USING (public.is_super_admin() OR puskesmas_id = public.get_user_puskesmas_id());
CREATE POLICY "invoices_insert" ON public.billing_invoices FOR INSERT
  WITH CHECK (public.is_super_admin() OR (public.get_user_role() IN ('admin','kasir') AND puskesmas_id = public.get_user_puskesmas_id()));
CREATE POLICY "invoices_update" ON public.billing_invoices FOR UPDATE
  USING (public.is_super_admin() OR (public.get_user_role() IN ('admin','kasir') AND puskesmas_id = public.get_user_puskesmas_id()));

-- Inpatient Rooms
CREATE POLICY "rooms_select" ON public.inpatient_rooms FOR SELECT
  USING (public.is_super_admin() OR puskesmas_id = public.get_user_puskesmas_id());
CREATE POLICY "rooms_insert" ON public.inpatient_rooms FOR INSERT
  WITH CHECK (public.is_super_admin() OR (public.get_user_role() = 'admin' AND puskesmas_id = public.get_user_puskesmas_id()));
CREATE POLICY "rooms_update" ON public.inpatient_rooms FOR UPDATE
  USING (public.is_super_admin() OR (public.get_user_role() = 'admin' AND puskesmas_id = public.get_user_puskesmas_id()));
CREATE POLICY "rooms_delete" ON public.inpatient_rooms FOR DELETE
  USING (public.is_super_admin() OR (public.get_user_role() = 'admin' AND puskesmas_id = public.get_user_puskesmas_id()));

-- Inpatient Beds
CREATE POLICY "beds_select" ON public.inpatient_beds FOR SELECT
  USING (public.is_super_admin() OR puskesmas_id = public.get_user_puskesmas_id());
CREATE POLICY "beds_insert" ON public.inpatient_beds FOR INSERT
  WITH CHECK (public.is_super_admin() OR (public.get_user_role() = 'admin' AND puskesmas_id = public.get_user_puskesmas_id()));
CREATE POLICY "beds_update" ON public.inpatient_beds FOR UPDATE
  USING (public.is_super_admin() OR (public.get_user_role() IN ('admin','perawat','dokter','bidan') AND puskesmas_id = public.get_user_puskesmas_id()));
CREATE POLICY "beds_delete" ON public.inpatient_beds FOR DELETE
  USING (public.is_super_admin() OR (public.get_user_role() = 'admin' AND puskesmas_id = public.get_user_puskesmas_id()));

-- Inpatient Admissions
CREATE POLICY "admissions_select" ON public.inpatient_admissions FOR SELECT
  USING (public.is_super_admin() OR puskesmas_id = public.get_user_puskesmas_id());
CREATE POLICY "admissions_insert" ON public.inpatient_admissions FOR INSERT
  WITH CHECK (public.is_super_admin() OR (public.get_user_role() IN ('admin','registrasi','perawat','dokter','bidan') AND puskesmas_id = public.get_user_puskesmas_id()));
CREATE POLICY "admissions_update" ON public.inpatient_admissions FOR UPDATE
  USING (public.is_super_admin() OR (public.get_user_role() IN ('admin','registrasi','perawat','dokter','bidan','kasir') AND puskesmas_id = public.get_user_puskesmas_id()));
CREATE POLICY "admissions_delete" ON public.inpatient_admissions FOR DELETE
  USING (public.is_super_admin() OR (public.get_user_role() = 'admin' AND puskesmas_id = public.get_user_puskesmas_id()));

-- Nursing Care Plans
CREATE POLICY "nursing_select" ON public.nursing_care_plans FOR SELECT
  USING (public.is_super_admin() OR puskesmas_id = public.get_user_puskesmas_id());
CREATE POLICY "nursing_insert" ON public.nursing_care_plans FOR INSERT
  WITH CHECK (public.is_super_admin() OR (public.get_user_role() IN ('admin','perawat','dokter','bidan') AND puskesmas_id = public.get_user_puskesmas_id()));
CREATE POLICY "nursing_update" ON public.nursing_care_plans FOR UPDATE
  USING (public.is_super_admin() OR (public.get_user_role() IN ('admin','perawat','dokter','bidan') AND puskesmas_id = public.get_user_puskesmas_id()));
CREATE POLICY "nursing_delete" ON public.nursing_care_plans FOR DELETE
  USING (public.is_super_admin() OR (public.get_user_role() = 'admin' AND puskesmas_id = public.get_user_puskesmas_id()));

-- Vital Sign Observations
CREATE POLICY "vitals_select" ON public.vital_sign_observations FOR SELECT
  USING (public.is_super_admin() OR puskesmas_id = public.get_user_puskesmas_id());
CREATE POLICY "vitals_insert" ON public.vital_sign_observations FOR INSERT
  WITH CHECK (public.is_super_admin() OR (public.get_user_role() IN ('admin','perawat','dokter','bidan') AND puskesmas_id = public.get_user_puskesmas_id()));
CREATE POLICY "vitals_update" ON public.vital_sign_observations FOR UPDATE
  USING (public.is_super_admin() OR (public.get_user_role() IN ('admin','perawat','dokter','bidan') AND puskesmas_id = public.get_user_puskesmas_id()));
CREATE POLICY "vitals_delete" ON public.vital_sign_observations FOR DELETE
  USING (public.is_super_admin() OR (public.get_user_role() = 'admin' AND puskesmas_id = public.get_user_puskesmas_id()));

-- SatuSehat
CREATE POLICY "satusehat_tokens_select" ON public.satusehat_tokens FOR SELECT
  USING (public.is_super_admin() OR puskesmas_id = public.get_user_puskesmas_id());
CREATE POLICY "satusehat_tokens_manage" ON public.satusehat_tokens FOR ALL
  USING (public.is_super_admin() OR (public.get_user_role() = 'admin' AND puskesmas_id = public.get_user_puskesmas_id()))
  WITH CHECK (public.is_super_admin() OR (public.get_user_role() = 'admin' AND puskesmas_id = public.get_user_puskesmas_id()));

CREATE POLICY "integrasi_satusehat_select" ON public.integrasi_satusehat FOR SELECT
  USING (public.is_super_admin() OR puskesmas_id = public.get_user_puskesmas_id());
CREATE POLICY "integrasi_satusehat_manage" ON public.integrasi_satusehat FOR ALL
  USING (public.is_super_admin() OR puskesmas_id = public.get_user_puskesmas_id())
  WITH CHECK (public.is_super_admin() OR puskesmas_id = public.get_user_puskesmas_id());

-- Audit Logs
CREATE POLICY "audit_select" ON public.audit_logs FOR SELECT
  USING (public.is_super_admin() OR (public.get_user_role() = 'admin' AND puskesmas_id = public.get_user_puskesmas_id()));
CREATE POLICY "audit_insert" ON public.audit_logs FOR INSERT
  WITH CHECK (auth.role() = 'authenticated' AND (public.is_super_admin() OR puskesmas_id = public.get_user_puskesmas_id()));

-- ============================================
-- 8. RPC FUNCTIONS UNTUK MANAJEMEN USER & PUSKESMAS
-- ============================================

-- Seed poli standar saat membuat Puskesmas baru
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
    (p_puskesmas_id, 'IGD', 'Instalasi Gawat Darurat', 'E', 30, 'IGD', 'E'),
    (p_puskesmas_id, 'Laboratorium', 'Laboratorium Klinik', 'B', 50, NULL, NULL),
    (p_puskesmas_id, 'Farmasi', 'Apotek', 'F', 0, NULL, NULL);
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Buat akun user baru (Auth + Profile) tanpa logout sesi admin saat ini
-- Super Admin: bisa membuat role apa saja untuk puskesmas mana saja
-- Admin Puskesmas: hanya bisa membuat staff/admin untuk puskesmasnya sendiri (tidak bisa super_admin)
CREATE OR REPLACE FUNCTION public.admin_create_user(
  p_email TEXT,
  p_password TEXT,
  p_full_name TEXT,
  p_role TEXT DEFAULT 'registrasi',
  p_puskesmas_id TEXT DEFAULT NULL,
  p_phone TEXT DEFAULT NULL
)
RETURNS JSONB AS $$
DECLARE
  v_caller_role TEXT;
  v_caller_pkm TEXT;
  v_target_pkm TEXT;
  v_user_id UUID;
  v_email TEXT;
BEGIN
  v_caller_role := public.get_user_role();
  v_caller_pkm := public.get_user_puskesmas_id();

  IF v_caller_role NOT IN ('super_admin', 'admin') THEN
    RAISE EXCEPTION 'Tidak memiliki izin untuk membuat akun user';
  END IF;

  v_email := lower(trim(p_email));
  IF v_email = '' OR v_email IS NULL THEN
    RAISE EXCEPTION 'Email wajib diisi';
  END IF;

  IF p_password IS NULL OR length(p_password) < 6 THEN
    RAISE EXCEPTION 'Password minimal 6 karakter';
  END IF;

  IF p_role NOT IN ('super_admin','admin','registrasi','dokter','perawat','apoteker','lab_teknis','kasir','bidan') THEN
    RAISE EXCEPTION 'Role tidak valid: %', p_role;
  END IF;

  IF v_caller_role = 'admin' THEN
    IF p_role = 'super_admin' THEN
      RAISE EXCEPTION 'Admin Puskesmas tidak dapat membuat akun Super Admin';
    END IF;
    v_target_pkm := v_caller_pkm;
  ELSE
    -- Super Admin
    v_target_pkm := NULLIF(trim(COALESCE(p_puskesmas_id, '')), '');
  END IF;

  IF p_role <> 'super_admin' AND v_target_pkm IS NULL THEN
    RAISE EXCEPTION 'Puskesmas wajib dipilih untuk role %', p_role;
  END IF;

  IF EXISTS (SELECT 1 FROM auth.users WHERE lower(email) = v_email) THEN
    RAISE EXCEPTION 'Email % sudah terdaftar', v_email;
  END IF;

  v_user_id := gen_random_uuid();

  INSERT INTO auth.users (
    instance_id,
    id,
    aud,
    role,
    email,
    encrypted_password,
    email_confirmed_at,
    confirmation_token,
    recovery_token,
    email_change_token_new,
    email_change,
    raw_app_meta_data,
    raw_user_meta_data,
    created_at,
    updated_at
  ) VALUES (
    '00000000-0000-0000-0000-000000000000',
    v_user_id,
    'authenticated',
    'authenticated',
    v_email,
    extensions.crypt(p_password, extensions.gen_salt('bf')),
    now(),
    '',
    '',
    '',
    '',
    jsonb_build_object('provider', 'email', 'providers', ARRAY['email']),
    jsonb_build_object(
      'full_name', p_full_name,
      'role', p_role,
      'puskesmas_id', v_target_pkm,
      'phone', p_phone
    ),
    now(),
    now()
  );

  INSERT INTO auth.identities (
    id,
    user_id,
    provider_id,
    identity_data,
    provider,
    last_sign_in_at,
    created_at,
    updated_at
  ) VALUES (
    gen_random_uuid(),
    v_user_id,
    v_user_id::text,
    jsonb_build_object('sub', v_user_id::text, 'email', v_email, 'email_verified', true),
    'email',
    now(),
    now(),
    now()
  );

  -- Pastikan profile tersimpan dengan benar (upsert jika trigger sudah membuatnya)
  INSERT INTO public.profiles (id, full_name, email, phone, role, puskesmas_id, is_active)
  VALUES (v_user_id, p_full_name, v_email, NULLIF(p_phone, ''), p_role, v_target_pkm, true)
  ON CONFLICT (id) DO UPDATE SET
    full_name = EXCLUDED.full_name,
    email = EXCLUDED.email,
    phone = EXCLUDED.phone,
    role = EXCLUDED.role,
    puskesmas_id = EXCLUDED.puskesmas_id,
    is_active = true,
    updated_at = now();

  RETURN jsonb_build_object(
    'id', v_user_id,
    'email', v_email,
    'full_name', p_full_name,
    'role', p_role,
    'puskesmas_id', v_target_pkm
  );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Update profile user (role, nama, telepon, status aktif, puskesmas)
CREATE OR REPLACE FUNCTION public.admin_update_user(
  p_user_id UUID,
  p_full_name TEXT,
  p_role TEXT,
  p_puskesmas_id TEXT DEFAULT NULL,
  p_phone TEXT DEFAULT NULL,
  p_is_active BOOLEAN DEFAULT true
)
RETURNS VOID AS $$
DECLARE
  v_caller_role TEXT;
  v_caller_pkm TEXT;
  v_target_current_pkm TEXT;
  v_target_current_role TEXT;
BEGIN
  v_caller_role := public.get_user_role();
  v_caller_pkm := public.get_user_puskesmas_id();

  IF v_caller_role NOT IN ('super_admin', 'admin') THEN
    RAISE EXCEPTION 'Tidak memiliki izin untuk mengubah akun user';
  END IF;

  SELECT puskesmas_id, role INTO v_target_current_pkm, v_target_current_role
  FROM public.profiles
  WHERE id = p_user_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'User tidak ditemukan';
  END IF;

  IF v_caller_role = 'admin' THEN
    IF v_target_current_pkm IS DISTINCT FROM v_caller_pkm OR v_target_current_role = 'super_admin' THEN
      RAISE EXCEPTION 'Admin Puskesmas hanya dapat mengubah user di puskesmasnya sendiri';
    END IF;
    IF p_role = 'super_admin' THEN
      RAISE EXCEPTION 'Admin Puskesmas tidak dapat menetapkan role Super Admin';
    END IF;
  END IF;

  UPDATE public.profiles
  SET
    full_name = COALESCE(NULLIF(p_full_name, ''), full_name),
    role = p_role,
    puskesmas_id = CASE
      WHEN v_caller_role = 'super_admin' THEN NULLIF(trim(COALESCE(p_puskesmas_id, '')), '')
      ELSE v_caller_pkm
    END,
    phone = NULLIF(p_phone, ''),
    is_active = COALESCE(p_is_active, true),
    updated_at = now()
  WHERE id = p_user_id;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

GRANT EXECUTE ON FUNCTION public.seed_default_puskesmas_clinics(TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_create_user(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_update_user(UUID, TEXT, TEXT, TEXT, TEXT, BOOLEAN) TO authenticated;
