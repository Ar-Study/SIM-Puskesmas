-- Migration: Fix Lab Order Delete/Update RLS, Add IGD Triage, and Add Radiologi Module
-- ====================================================================================

-- 1. Fix Lab Orders RLS & Tenant Trigger (allow deleting/cancelling ordered lab tests from poli)
DROP TRIGGER IF EXISTS trg_set_puskesmas_lab_orders ON public.lab_orders;
CREATE TRIGGER trg_set_puskesmas_lab_orders
  BEFORE INSERT ON public.lab_orders
  FOR EACH ROW EXECUTE FUNCTION public.set_puskesmas_id_from_visit_or_user();

DROP POLICY IF EXISTS "lab_orders_insert" ON public.lab_orders;
CREATE POLICY "lab_orders_insert" ON public.lab_orders FOR INSERT
  WITH CHECK (
    public.is_super_admin()
    OR (
      public.get_user_role() IN ('admin', 'dokter', 'perawat', 'bidan')
      AND (
        puskesmas_id = public.get_user_puskesmas_id()
        OR EXISTS (
          SELECT 1 FROM public.patient_visitations pv
          WHERE pv.visit_id = visit_id AND pv.puskesmas_id = public.get_user_puskesmas_id()
        )
      )
    )
  );

DROP POLICY IF EXISTS "lab_orders_update" ON public.lab_orders;
CREATE POLICY "lab_orders_update" ON public.lab_orders FOR UPDATE
  USING (
    public.is_super_admin()
    OR (
      public.get_user_role() IN ('admin', 'dokter', 'perawat', 'bidan', 'lab_teknis')
      AND puskesmas_id = public.get_user_puskesmas_id()
    )
  );

DROP POLICY IF EXISTS "lab_orders_delete" ON public.lab_orders;
CREATE POLICY "lab_orders_delete" ON public.lab_orders FOR DELETE
  USING (
    public.is_super_admin()
    OR (
      public.get_user_role() IN ('admin', 'dokter', 'perawat', 'bidan')
      AND puskesmas_id = public.get_user_puskesmas_id()
    )
  );

-- 2. Add IGD Triage fields on patient_visitations
ALTER TABLE public.patient_visitations
  ADD COLUMN IF NOT EXISTS triage_level TEXT CHECK (triage_level IN ('merah', 'kuning', 'hijau', 'hitam')),
  ADD COLUMN IF NOT EXISTS triage_notes TEXT;

-- 3. Add 'radiologi' role to profiles CHECK constraint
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
  CHECK (role IN ('super_admin', 'admin', 'registrasi', 'dokter', 'perawat', 'apoteker', 'lab_teknis', 'radiologi', 'kasir', 'bidan'));

-- 4. Radiology Test Catalog (Global Reference) & Radiology Orders (Per-Tenant)
CREATE TABLE IF NOT EXISTS public.radiology_test_catalog (
  id SERIAL PRIMARY KEY,
  test_name TEXT NOT NULL,
  modality TEXT DEFAULT 'X-Ray',
  category TEXT,
  price NUMERIC DEFAULT 0,
  preparation TEXT,
  description TEXT,
  is_active BOOLEAN DEFAULT true,
  created_at TIMESTAMPTZ DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.radiology_orders (
  id SERIAL PRIMARY KEY,
  visit_id TEXT NOT NULL REFERENCES public.patient_visitations(visit_id) ON DELETE CASCADE,
  puskesmas_id TEXT REFERENCES public.puskesmas(puskesmas_id) ON DELETE CASCADE DEFAULT public.get_user_puskesmas_id(),
  catalog_id INTEGER REFERENCES public.radiology_test_catalog(id),
  test_name TEXT NOT NULL,
  modality TEXT,
  category TEXT,
  clinical_indication TEXT,
  order_date TIMESTAMPTZ DEFAULT now(),
  status TEXT DEFAULT 'ordered' CHECK (status IN ('ordered', 'in_progress', 'completed', 'cancelled')),
  findings TEXT,
  impression TEXT,
  notes TEXT,
  created_by UUID REFERENCES public.profiles(id),
  completed_by UUID REFERENCES public.profiles(id),
  completed_at TIMESTAMPTZ
);

CREATE INDEX IF NOT EXISTS idx_radiology_orders_visit ON public.radiology_orders(visit_id);
CREATE INDEX IF NOT EXISTS idx_radiology_orders_status ON public.radiology_orders(status);
CREATE INDEX IF NOT EXISTS idx_radiology_orders_puskesmas ON public.radiology_orders(puskesmas_id);

DROP TRIGGER IF EXISTS trg_set_puskesmas_radiology_orders ON public.radiology_orders;
CREATE TRIGGER trg_set_puskesmas_radiology_orders
  BEFORE INSERT ON public.radiology_orders
  FOR EACH ROW EXECUTE FUNCTION public.set_puskesmas_id_from_visit_or_user();

ALTER TABLE public.radiology_test_catalog ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.radiology_orders ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "radiology_catalog_select" ON public.radiology_test_catalog;
CREATE POLICY "radiology_catalog_select" ON public.radiology_test_catalog FOR SELECT
  USING (auth.role() = 'authenticated');

DROP POLICY IF EXISTS "radiology_catalog_manage" ON public.radiology_test_catalog;
CREATE POLICY "radiology_catalog_manage" ON public.radiology_test_catalog FOR ALL
  USING (public.get_user_role() IN ('super_admin', 'admin', 'radiologi'))
  WITH CHECK (public.get_user_role() IN ('super_admin', 'admin', 'radiologi'));

DROP POLICY IF EXISTS "radiology_orders_select" ON public.radiology_orders;
CREATE POLICY "radiology_orders_select" ON public.radiology_orders FOR SELECT
  USING (public.is_super_admin() OR puskesmas_id = public.get_user_puskesmas_id());

DROP POLICY IF EXISTS "radiology_orders_insert" ON public.radiology_orders;
CREATE POLICY "radiology_orders_insert" ON public.radiology_orders FOR INSERT
  WITH CHECK (
    public.is_super_admin()
    OR (
      public.get_user_role() IN ('admin', 'dokter', 'perawat', 'bidan')
      AND (
        puskesmas_id = public.get_user_puskesmas_id()
        OR EXISTS (
          SELECT 1 FROM public.patient_visitations pv
          WHERE pv.visit_id = visit_id AND pv.puskesmas_id = public.get_user_puskesmas_id()
        )
      )
    )
  );

DROP POLICY IF EXISTS "radiology_orders_update" ON public.radiology_orders;
CREATE POLICY "radiology_orders_update" ON public.radiology_orders FOR UPDATE
  USING (
    public.is_super_admin()
    OR (
      public.get_user_role() IN ('admin', 'dokter', 'perawat', 'bidan', 'lab_teknis', 'radiologi')
      AND puskesmas_id = public.get_user_puskesmas_id()
    )
  );

DROP POLICY IF EXISTS "radiology_orders_delete" ON public.radiology_orders;
CREATE POLICY "radiology_orders_delete" ON public.radiology_orders FOR DELETE
  USING (
    public.is_super_admin()
    OR (
      public.get_user_role() IN ('admin', 'dokter', 'perawat', 'bidan')
      AND puskesmas_id = public.get_user_puskesmas_id()
    )
  );

-- Seed standard radiology & diagnostic imaging tests if empty
INSERT INTO public.radiology_test_catalog (test_name, modality, category, price, preparation, description)
SELECT * FROM (VALUES
  ('Foto Thorax PA', 'X-Ray', 'Radiografi Konvensional', 85000, 'Lepaskan benda logam di area dada', 'Pemeriksaan foto rontgen dada proyeksi PA'),
  ('Foto Thorax AP / Lateral', 'X-Ray', 'Radiografi Konvensional', 110000, 'Lepaskan benda logam di area dada', 'Pemeriksaan foto rontgen dada 2 posisi'),
  ('Foto Ekstremitas (Tangan/Kaki/Lengan/Tungkai)', 'X-Ray', 'Radiografi Konvensional', 80000, 'Bebaskan area ekstremitas dari perhiasan/logam', 'Evaluasi fraktur, dislokasi, atau kelainan tulang'),
  ('Foto Abdomen Polos (BNO)', 'X-Ray', 'Radiografi Konvensional', 95000, 'Tidak ada persiapan khusus untuk cito/IGD', 'Evaluasi ileus, perforasi, atau batu saluran kemih'),
  ('Foto Kepala / Sinus Paranasal', 'X-Ray', 'Radiografi Konvensional', 95000, 'Lepaskan anting, kacamata, dan jepit rambut', 'Evaluasi sinusitis dan trauma kranial'),
  ('USG Abdomen Lengkap', 'USG', 'Ultrasonografi', 150000, 'Puasa 4-6 jam sebelum pemeriksaan (kecuali IGD)', 'Pemeriksaan hepar, empedu, ginjal, pankreas, limpa'),
  ('USG Obstetri / Kehamilan', 'USG', 'Ultrasonografi', 120000, 'Kandung kemih cukup terisi (trimester awal)', 'Pemeriksaan janin, plasenta, dan cairan ketuban'),
  ('USG Pelvis / Ginekologi', 'USG', 'Ultrasonografi', 125000, 'Minum air dan tahan BAK 1 jam sebelum USG', 'Evaluasi uterus dan adneksa'),
  ('EKG 12 Lead (Elektrokardiografi)', 'EKG', 'Diagnostik Jantung', 45000, 'Berbaring tenang saat perekaman', 'Pemeriksaan aktivitas listrik jantung'),
  ('Foto Dental Periapikal / Panoramik', 'X-Ray', 'Radiologi Gigi', 75000, 'Lepaskan prothesis/logam area mulut', 'Evaluasi akar gigi dan rahang')
) AS v(test_name, modality, category, price, preparation, description)
WHERE NOT EXISTS (SELECT 1 FROM public.radiology_test_catalog);

-- 5. Update recalculate_visit_invoice to also include radiology_orders & update billing trigger
CREATE OR REPLACE FUNCTION public.recalculate_visit_invoice(p_visit_id TEXT)
RETURNS VOID AS $$
DECLARE
  v_puskesmas_id TEXT;
  v_treatment_total NUMERIC := 0;
  v_lab_total NUMERIC := 0;
  v_radiology_total NUMERIC := 0;
  v_drug_total NUMERIC := 0;
  v_grand_total NUMERIC := 0;
  v_has_items BOOLEAN := false;
  v_existing_status TEXT;
  v_existing_discount NUMERIC := 0;
BEGIN
  IF p_visit_id IS NULL THEN
    RETURN;
  END IF;

  SELECT puskesmas_id INTO v_puskesmas_id
  FROM public.patient_visitations
  WHERE visit_id = p_visit_id;

  IF NOT FOUND THEN
    RETURN;
  END IF;

  SELECT COALESCE(SUM(COALESCE(amount, 0)), 0)
  INTO v_treatment_total
  FROM public.treatment_bills
  WHERE visit_id = p_visit_id;

  SELECT COALESCE(SUM(COALESCE(ltc.price, 0)), 0)
  INTO v_lab_total
  FROM public.lab_orders lo
  LEFT JOIN public.lab_test_catalog ltc ON ltc.id = lo.catalog_id
  WHERE lo.visit_id = p_visit_id
    AND lo.status <> 'cancelled';

  SELECT COALESCE(SUM(COALESCE(rtc.price, 0)), 0)
  INTO v_radiology_total
  FROM public.radiology_orders ro
  LEFT JOIN public.radiology_test_catalog rtc ON rtc.id = ro.catalog_id
  WHERE ro.visit_id = p_visit_id
    AND ro.status <> 'cancelled';

  SELECT COALESCE(SUM(COALESCE(pi.total_price, 0)), 0)
  INTO v_drug_total
  FROM public.prescription_items pi
  JOIN public.prescriptions p ON p.id = pi.prescription_id
  WHERE p.visit_id = p_visit_id
    AND p.status <> 'cancelled';

  v_grand_total := v_treatment_total + v_lab_total + v_radiology_total + v_drug_total;

  v_has_items := EXISTS (SELECT 1 FROM public.treatment_bills WHERE visit_id = p_visit_id)
    OR EXISTS (SELECT 1 FROM public.lab_orders WHERE visit_id = p_visit_id AND status <> 'cancelled')
    OR EXISTS (SELECT 1 FROM public.radiology_orders WHERE visit_id = p_visit_id AND status <> 'cancelled')
    OR EXISTS (
      SELECT 1
      FROM public.prescription_items pi
      JOIN public.prescriptions p ON p.id = pi.prescription_id
      WHERE p.visit_id = p_visit_id AND p.status <> 'cancelled'
    );

  SELECT status, COALESCE(discount, 0)
  INTO v_existing_status, v_existing_discount
  FROM public.billing_invoices
  WHERE visit_id = p_visit_id;

  IF FOUND THEN
    IF v_existing_status IN ('unpaid', 'partial') THEN
      UPDATE public.billing_invoices
      SET
        total_amount = v_grand_total,
        net_amount = GREATEST(0, v_grand_total - COALESCE(v_existing_discount, 0)),
        puskesmas_id = COALESCE(puskesmas_id, v_puskesmas_id)
      WHERE visit_id = p_visit_id
        AND status IN ('unpaid', 'partial');
    END IF;
  ELSIF v_has_items THEN
    INSERT INTO public.billing_invoices (
      visit_id,
      puskesmas_id,
      total_amount,
      discount,
      net_amount,
      status
    ) VALUES (
      p_visit_id,
      v_puskesmas_id,
      v_grand_total,
      0,
      v_grand_total,
      'unpaid'
    )
    ON CONFLICT (visit_id) DO UPDATE
    SET
      total_amount = EXCLUDED.total_amount,
      net_amount = GREATEST(0, EXCLUDED.total_amount - COALESCE(public.billing_invoices.discount, 0)),
      puskesmas_id = COALESCE(public.billing_invoices.puskesmas_id, EXCLUDED.puskesmas_id)
    WHERE public.billing_invoices.status IN ('unpaid', 'partial');
  END IF;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

DROP TRIGGER IF EXISTS trg_sync_invoice_radiology_orders ON public.radiology_orders;
CREATE TRIGGER trg_sync_invoice_radiology_orders
  AFTER INSERT OR UPDATE OR DELETE ON public.radiology_orders
  FOR EACH ROW EXECUTE FUNCTION public.trg_sync_invoice_from_visit_table();

-- Allow radiologi role to update billing_invoices via trigger/session if needed
DROP POLICY IF EXISTS "invoices_insert" ON public.billing_invoices;
CREATE POLICY "invoices_insert" ON public.billing_invoices FOR INSERT
  WITH CHECK (
    public.is_super_admin()
    OR (
      public.get_user_role() IN ('admin', 'kasir', 'dokter', 'perawat', 'bidan', 'apoteker', 'lab_teknis', 'radiologi')
      AND (
        puskesmas_id = public.get_user_puskesmas_id()
        OR EXISTS (
          SELECT 1 FROM public.patient_visitations pv
          WHERE pv.visit_id = visit_id AND pv.puskesmas_id = public.get_user_puskesmas_id()
        )
      )
    )
  );

DROP POLICY IF EXISTS "invoices_update" ON public.billing_invoices;
CREATE POLICY "invoices_update" ON public.billing_invoices FOR UPDATE
  USING (
    public.is_super_admin()
    OR (
      public.get_user_role() IN ('admin', 'kasir', 'dokter', 'perawat', 'bidan', 'apoteker', 'lab_teknis', 'radiologi')
      AND puskesmas_id = public.get_user_puskesmas_id()
    )
  );
