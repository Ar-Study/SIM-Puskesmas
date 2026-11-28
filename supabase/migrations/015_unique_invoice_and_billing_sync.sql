-- Migration: Enforce Unique Invoice per Visit & Auto-Sync Billing Charges
-- =========================================================================
-- 1. Menghapus duplikat billing_invoices per visit_id (mempertahankan yang sudah
--    dibayar atau yang paling relevan/terbaru) dan menambahkan UNIQUE(visit_id)
--    agar tidak bisa membuat tagihan berulang kali untuk kunjungan yang sama.
-- 2. Menyinkronkan total_amount & net_amount billing_invoices secara otomatis
--    setiap kali treatment_bills, lab_orders, prescriptions, atau
--    prescription_items ditambah, diubah, atau dibatalkan/dihapus.

-- Step 1: Deduplicate existing billing_invoices per visit_id
WITH ranked_invoices AS (
  SELECT
    invoice_id,
    ROW_NUMBER() OVER (
      PARTITION BY visit_id
      ORDER BY
        CASE status
          WHEN 'paid' THEN 1
          WHEN 'partial' THEN 2
          WHEN 'unpaid' THEN 3
          ELSE 4
        END ASC,
        COALESCE(net_amount, 0) DESC,
        created_at ASC,
        invoice_id ASC
    ) AS rn
  FROM public.billing_invoices
)
DELETE FROM public.billing_invoices
WHERE invoice_id IN (
  SELECT invoice_id FROM ranked_invoices WHERE rn > 1
);

-- Step 2: Add UNIQUE constraint on billing_invoices(visit_id)
ALTER TABLE public.billing_invoices
  DROP CONSTRAINT IF EXISTS billing_invoices_visit_id_key;

ALTER TABLE public.billing_invoices
  ADD CONSTRAINT billing_invoices_visit_id_key UNIQUE (visit_id);

-- Step 3: Function to recalculate & upsert billing_invoices for a visit
CREATE OR REPLACE FUNCTION public.recalculate_visit_invoice(p_visit_id TEXT)
RETURNS VOID AS $$
DECLARE
  v_puskesmas_id TEXT;
  v_treatment_total NUMERIC := 0;
  v_lab_total NUMERIC := 0;
  v_drug_total NUMERIC := 0;
  v_grand_total NUMERIC := 0;
  v_has_items BOOLEAN := false;
  v_existing_status TEXT;
  v_existing_discount NUMERIC := 0;
BEGIN
  IF p_visit_id IS NULL THEN
    RETURN;
  END IF;

  -- Do nothing if the visit itself is already removed (e.g., cascade delete)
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

  SELECT COALESCE(SUM(COALESCE(pi.total_price, 0)), 0)
  INTO v_drug_total
  FROM public.prescription_items pi
  JOIN public.prescriptions p ON p.id = pi.prescription_id
  WHERE p.visit_id = p_visit_id
    AND p.status <> 'cancelled';

  v_grand_total := v_treatment_total + v_lab_total + v_drug_total;

  v_has_items := EXISTS (SELECT 1 FROM public.treatment_bills WHERE visit_id = p_visit_id)
    OR EXISTS (SELECT 1 FROM public.lab_orders WHERE visit_id = p_visit_id AND status <> 'cancelled')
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

-- Step 4: Triggers on treatment_bills, lab_orders, prescriptions, prescription_items
CREATE OR REPLACE FUNCTION public.trg_sync_invoice_from_visit_table()
RETURNS TRIGGER AS $$
DECLARE
  v_visit_id TEXT;
BEGIN
  v_visit_id := COALESCE(NEW.visit_id, OLD.visit_id);
  PERFORM public.recalculate_visit_invoice(v_visit_id);
  RETURN COALESCE(NEW, OLD);
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

CREATE OR REPLACE FUNCTION public.trg_sync_invoice_from_prescription_items()
RETURNS TRIGGER AS $$
DECLARE
  v_visit_id TEXT;
  v_rx_id INTEGER;
BEGIN
  v_rx_id := COALESCE(NEW.prescription_id, OLD.prescription_id);
  SELECT visit_id INTO v_visit_id
  FROM public.prescriptions
  WHERE id = v_rx_id;

  IF v_visit_id IS NOT NULL THEN
    PERFORM public.recalculate_visit_invoice(v_visit_id);
  END IF;

  RETURN COALESCE(NEW, OLD);
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

DROP TRIGGER IF EXISTS trg_sync_invoice_treatment_bills ON public.treatment_bills;
CREATE TRIGGER trg_sync_invoice_treatment_bills
  AFTER INSERT OR UPDATE OR DELETE ON public.treatment_bills
  FOR EACH ROW EXECUTE FUNCTION public.trg_sync_invoice_from_visit_table();

DROP TRIGGER IF EXISTS trg_sync_invoice_lab_orders ON public.lab_orders;
CREATE TRIGGER trg_sync_invoice_lab_orders
  AFTER INSERT OR UPDATE OR DELETE ON public.lab_orders
  FOR EACH ROW EXECUTE FUNCTION public.trg_sync_invoice_from_visit_table();

DROP TRIGGER IF EXISTS trg_sync_invoice_prescriptions ON public.prescriptions;
CREATE TRIGGER trg_sync_invoice_prescriptions
  AFTER INSERT OR UPDATE OR DELETE ON public.prescriptions
  FOR EACH ROW EXECUTE FUNCTION public.trg_sync_invoice_from_visit_table();

DROP TRIGGER IF EXISTS trg_sync_invoice_prescription_items ON public.prescription_items;
CREATE TRIGGER trg_sync_invoice_prescription_items
  AFTER INSERT OR UPDATE OR DELETE ON public.prescription_items
  FOR EACH ROW EXECUTE FUNCTION public.trg_sync_invoice_from_prescription_items();

-- Step 5: Ensure clinical & pharmacy/lab roles can also insert/update billing_invoices cleanly
DROP POLICY IF EXISTS "invoices_insert" ON public.billing_invoices;
CREATE POLICY "invoices_insert" ON public.billing_invoices FOR INSERT
  WITH CHECK (
    public.is_super_admin()
    OR (
      public.get_user_role() IN ('admin', 'kasir', 'dokter', 'perawat', 'bidan', 'apoteker', 'lab_teknis')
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
      public.get_user_role() IN ('admin', 'kasir', 'dokter', 'perawat', 'bidan', 'apoteker', 'lab_teknis')
      AND puskesmas_id = public.get_user_puskesmas_id()
    )
  );

-- Step 6: Backfill existing visits that already ordered treatments, lab, or prescriptions
DO $$
DECLARE
  v_rec RECORD;
BEGIN
  FOR v_rec IN (
    SELECT visit_id FROM public.billing_invoices
    UNION
    SELECT visit_id FROM public.treatment_bills
    UNION
    SELECT visit_id FROM public.lab_orders WHERE status <> 'cancelled'
    UNION
    SELECT p.visit_id
    FROM public.prescriptions p
    JOIN public.prescription_items pi ON pi.prescription_id = p.id
    WHERE p.status <> 'cancelled'
  ) LOOP
    PERFORM public.recalculate_visit_invoice(v_rec.visit_id);
  END LOOP;
END $$;
