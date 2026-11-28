-- Migration: Fix RLS for Billing Invoices & Treatment Bills
-- =============================================
-- Mengizinkan dokter, perawat, bidan, kasir, dan admin pada Puskesmas yang sama
-- untuk membuat/memperbarui tagihan (treatment_bills & billing_invoices),
-- serta memastikan puskesmas_id terisi otomatis dari patient_visitations bila NULL.

CREATE OR REPLACE FUNCTION public.set_puskesmas_id_from_visit_or_user()
RETURNS TRIGGER AS $$
BEGIN
  IF NEW.puskesmas_id IS NULL AND NEW.visit_id IS NOT NULL THEN
    SELECT puskesmas_id INTO NEW.puskesmas_id
    FROM public.patient_visitations
    WHERE visit_id = NEW.visit_id;
  END IF;

  IF NEW.puskesmas_id IS NULL THEN
    NEW.puskesmas_id := public.get_user_puskesmas_id();
  END IF;

  RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

DROP TRIGGER IF EXISTS trg_set_puskesmas_billing_invoices ON public.billing_invoices;
CREATE TRIGGER trg_set_puskesmas_billing_invoices
  BEFORE INSERT ON public.billing_invoices
  FOR EACH ROW EXECUTE FUNCTION public.set_puskesmas_id_from_visit_or_user();

DROP TRIGGER IF EXISTS trg_set_puskesmas_treatment_bills ON public.treatment_bills;
CREATE TRIGGER trg_set_puskesmas_treatment_bills
  BEFORE INSERT ON public.treatment_bills
  FOR EACH ROW EXECUTE FUNCTION public.set_puskesmas_id_from_visit_or_user();

-- Reset policies on billing_invoices
DROP POLICY IF EXISTS "invoices_select" ON public.billing_invoices;
DROP POLICY IF EXISTS "invoices_insert" ON public.billing_invoices;
DROP POLICY IF EXISTS "invoices_update" ON public.billing_invoices;
DROP POLICY IF EXISTS "invoices_delete" ON public.billing_invoices;

CREATE POLICY "invoices_select" ON public.billing_invoices FOR SELECT
  USING (public.is_super_admin() OR puskesmas_id = public.get_user_puskesmas_id());

CREATE POLICY "invoices_insert" ON public.billing_invoices FOR INSERT
  WITH CHECK (
    public.is_super_admin()
    OR (
      public.get_user_role() IN ('admin', 'kasir', 'dokter', 'perawat', 'bidan')
      AND (
        puskesmas_id = public.get_user_puskesmas_id()
        OR EXISTS (
          SELECT 1 FROM public.patient_visitations pv
          WHERE pv.visit_id = visit_id AND pv.puskesmas_id = public.get_user_puskesmas_id()
        )
      )
    )
  );

CREATE POLICY "invoices_update" ON public.billing_invoices FOR UPDATE
  USING (
    public.is_super_admin()
    OR (
      public.get_user_role() IN ('admin', 'kasir', 'dokter', 'perawat', 'bidan')
      AND puskesmas_id = public.get_user_puskesmas_id()
    )
  );

CREATE POLICY "invoices_delete" ON public.billing_invoices FOR DELETE
  USING (
    public.is_super_admin()
    OR (public.get_user_role() = 'admin' AND puskesmas_id = public.get_user_puskesmas_id())
  );

-- Reset policies on treatment_bills (allow perawat & bidan too)
DROP POLICY IF EXISTS "bills_select" ON public.treatment_bills;
DROP POLICY IF EXISTS "bills_insert" ON public.treatment_bills;
DROP POLICY IF EXISTS "bills_update" ON public.treatment_bills;
DROP POLICY IF EXISTS "bills_delete" ON public.treatment_bills;

CREATE POLICY "bills_select" ON public.treatment_bills FOR SELECT
  USING (public.is_super_admin() OR puskesmas_id = public.get_user_puskesmas_id());

CREATE POLICY "bills_insert" ON public.treatment_bills FOR INSERT
  WITH CHECK (
    public.is_super_admin()
    OR (
      public.get_user_role() IN ('admin', 'dokter', 'perawat', 'bidan', 'kasir')
      AND (
        puskesmas_id = public.get_user_puskesmas_id()
        OR EXISTS (
          SELECT 1 FROM public.patient_visitations pv
          WHERE pv.visit_id = visit_id AND pv.puskesmas_id = public.get_user_puskesmas_id()
        )
      )
    )
  );

CREATE POLICY "bills_delete" ON public.treatment_bills FOR DELETE
  USING (
    public.is_super_admin()
    OR (
      public.get_user_role() IN ('admin', 'dokter', 'kasir')
      AND puskesmas_id = public.get_user_puskesmas_id()
    )
  );
