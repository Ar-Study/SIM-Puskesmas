-- Migration: Hybrid Drug Architecture (Global Catalog + Per-Puskesmas Inventory & Batches)
-- =============================================
-- Diagnosa (`diagnoses`) bersifat GLOBAL.
-- Obat bersifat HIBRIDA:
--   1. `drug_catalogs` (GLOBAL)       : Referensi standar obat (DOEN/Fornas/KFA) dikelola Super Admin.
--   2. `drugs` (PER PUSKESMAS)        : Item aktif, harga, stok, sumber anggaran, status per tenant.
--   3. `drug_batches` (PER PUSKESMAS) : Stok per batch & tanggal kadaluarsa (FEFO).
--   4. `drug_stock_logs` (PER PUSKESMAS): Mutasi stok masuk/keluar/penyesuaian.

-- ============================================
-- 1. KATALOG OBAT GLOBAL
-- ============================================
CREATE TABLE IF NOT EXISTS public.drug_catalogs (
  catalog_id TEXT PRIMARY KEY DEFAULT ('CAT-DRG-' || upper(substr(md5(random()::text), 1, 6))),
  kfa_code TEXT UNIQUE,
  name TEXT NOT NULL,
  generic_name TEXT,
  category TEXT,
  dosage_form TEXT,
  strength TEXT,
  unit TEXT NOT NULL DEFAULT 'tablet',
  manufacturer TEXT,
  is_fornas BOOLEAN DEFAULT true,
  is_active BOOLEAN DEFAULT true,
  created_at TIMESTAMPTZ DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_drug_catalogs_name ON public.drug_catalogs(name);
CREATE INDEX IF NOT EXISTS idx_drug_catalogs_category ON public.drug_catalogs(category);

-- ============================================
-- 2. PERKAYA TABEL DRUGS (PER PUSKESMAS)
-- ============================================
ALTER TABLE public.drugs
  ADD COLUMN IF NOT EXISTS catalog_id TEXT REFERENCES public.drug_catalogs(catalog_id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS funding_source TEXT DEFAULT 'BLUD';

DO $$
DECLARE
  r RECORD;
BEGIN
  FOR r IN
    SELECT conname
    FROM pg_constraint
    WHERE conrelid = 'public.drugs'::regclass
      AND contype = 'c'
      AND pg_get_constraintdef(oid) LIKE '%funding_source%'
  LOOP
    EXECUTE format('ALTER TABLE public.drugs DROP CONSTRAINT IF EXISTS %I', r.conname);
  END LOOP;
END $$;

ALTER TABLE public.drugs
  ADD CONSTRAINT drugs_funding_source_check
  CHECK (funding_source IN ('APBD', 'DAK', 'DROPING', 'BLUD', 'JKN', 'HIBAH', 'LAINNYA'));

UPDATE public.drugs
SET funding_source = 'BLUD'
WHERE funding_source IS NULL;

DROP INDEX IF EXISTS public.idx_drugs_pkm_catalog_unique;
CREATE UNIQUE INDEX idx_drugs_pkm_catalog_unique
  ON public.drugs (puskesmas_id, catalog_id)
  WHERE catalog_id IS NOT NULL;

-- ============================================
-- 3. TABEL BATCH OBAT PER PUSKESMAS
-- ============================================
CREATE TABLE IF NOT EXISTS public.drug_batches (
  batch_id TEXT PRIMARY KEY DEFAULT ('BCH-' || upper(substr(md5(random()::text), 1, 8))),
  puskesmas_id TEXT NOT NULL REFERENCES public.puskesmas(puskesmas_id) ON DELETE CASCADE
    DEFAULT public.get_user_puskesmas_id(),
  drug_id TEXT NOT NULL REFERENCES public.drugs(drug_id) ON DELETE CASCADE,
  batch_number TEXT NOT NULL,
  expiry_date DATE,
  funding_source TEXT DEFAULT 'BLUD'
    CHECK (funding_source IN ('APBD', 'DAK', 'DROPING', 'BLUD', 'JKN', 'HIBAH', 'LAINNYA')),
  qty_initial INTEGER NOT NULL DEFAULT 0 CHECK (qty_initial >= 0),
  qty_remaining INTEGER NOT NULL DEFAULT 0 CHECK (qty_remaining >= 0),
  buy_price NUMERIC DEFAULT 0,
  received_at DATE DEFAULT CURRENT_DATE,
  created_at TIMESTAMPTZ DEFAULT now(),
  UNIQUE (puskesmas_id, drug_id, batch_number)
);

CREATE INDEX IF NOT EXISTS idx_drug_batches_pkm ON public.drug_batches(puskesmas_id);
CREATE INDEX IF NOT EXISTS idx_drug_batches_drug ON public.drug_batches(drug_id);
CREATE INDEX IF NOT EXISTS idx_drug_batches_expiry ON public.drug_batches(expiry_date);

DROP TRIGGER IF EXISTS trg_set_puskesmas_drug_batches ON public.drug_batches;
CREATE TRIGGER trg_set_puskesmas_drug_batches
  BEFORE INSERT ON public.drug_batches
  FOR EACH ROW EXECUTE FUNCTION public.set_puskesmas_id_from_user();

-- ============================================
-- 4. SEED KATALOG OBAT GLOBAL & LINK DATA EKSISTING
-- ============================================
INSERT INTO public.drug_catalogs (catalog_id, name, generic_name, category, dosage_form, unit, is_fornas) VALUES
  ('CAT-DRG-001', 'Paracetamol 500mg', 'Paracetamol', 'Analgesik', 'Tablet', 'tablet', true),
  ('CAT-DRG-002', 'Amoxicillin 500mg', 'Amoxicillin', 'Antibiotik', 'Kaplet', 'kaplet', true),
  ('CAT-DRG-003', 'Omeprazol 20mg', 'Omeprazol', 'Gastrointestinal', 'Kaplet', 'kaplet', true),
  ('CAT-DRG-004', 'Metformin 500mg', 'Metformin', 'Endokrin', 'Tablet', 'tablet', true),
  ('CAT-DRG-005', 'Amlodipine 5mg', 'Amlodipine', 'Kardiovaskular', 'Tablet', 'tablet', true),
  ('CAT-DRG-006', 'Cetirizine 10mg', 'Cetirizine', 'Antihistamin', 'Tablet', 'tablet', true),
  ('CAT-DRG-007', 'Salbutamol Nebulizer', 'Salbutamol', 'Respirasi', 'Nebulizer', 'kotak', true),
  ('CAT-DRG-008', 'Ringer Lactat 500ml', 'Ringer Lactat', 'Lainnya', 'Botol', 'botol', true),
  ('CAT-DRG-009', 'NaCl 0.9% 500ml', 'Natrium Klorida', 'Lainnya', 'Botol', 'botol', true),
  ('CAT-DRG-010', 'Diclofenac 50mg', 'Diclofenac', 'Analgesik', 'Tablet', 'tablet', true),
  ('CAT-DRG-011', 'Ciprofloxacin 500mg', 'Ciprofloxacin', 'Antibiotik', 'Tablet', 'tablet', true),
  ('CAT-DRG-012', 'Vitamin C 1000mg', 'Ascorbic Acid', 'Vitamin', 'Tablet', 'tablet', true),
  ('CAT-DRG-013', 'Vitamin B Complex', 'Vitamin B Kompleks', 'Vitamin', 'Tablet', 'tablet', true),
  ('CAT-DRG-014', 'ORS Sachet', 'Oral Rehydration Salt', 'Lainnya', 'Sachet', 'sachet', true),
  ('CAT-DRG-015', 'Ibuprofen 400mg', 'Ibuprofen', 'Analgesik', 'Tablet', 'tablet', true),
  ('CAT-DRG-016', 'Ranitidine 150mg', 'Ranitidine', 'Gastrointestinal', 'Tablet', 'tablet', true),
  ('CAT-DRG-017', 'Dexamethasone 0.5mg', 'Dexamethasone', 'Lainnya', 'Tablet', 'tablet', true),
  ('CAT-DRG-018', 'Prednison 5mg', 'Prednison', 'Lainnya', 'Tablet', 'tablet', true),
  ('CAT-DRG-019', 'Antangin JRG', 'Herbal', 'Lainnya', 'Sachet', 'sachet', false),
  ('CAT-DRG-020', 'Vitamin A 200000 IU', 'Vitamin A', 'Vitamin', 'Kapsul', 'kapsul', true)
ON CONFLICT (catalog_id) DO NOTHING;

-- Hubungkan obat eksisting di tiap puskesmas ke katalog global jika namanya cocok
UPDATE public.drugs d
SET catalog_id = c.catalog_id
FROM public.drug_catalogs c
WHERE d.catalog_id IS NULL
  AND lower(trim(d.name)) = lower(trim(c.name));

-- ============================================
-- 5. RLS POLICIES
-- ============================================
ALTER TABLE public.drug_catalogs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.drug_batches ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "drug_catalogs_select" ON public.drug_catalogs;
DROP POLICY IF EXISTS "drug_catalogs_manage" ON public.drug_catalogs;

CREATE POLICY "drug_catalogs_select" ON public.drug_catalogs FOR SELECT
  USING (auth.role() = 'authenticated');
CREATE POLICY "drug_catalogs_manage" ON public.drug_catalogs FOR ALL
  USING (public.is_super_admin()) WITH CHECK (public.is_super_admin());

DROP POLICY IF EXISTS "drug_batches_select" ON public.drug_batches;
DROP POLICY IF EXISTS "drug_batches_insert" ON public.drug_batches;
DROP POLICY IF EXISTS "drug_batches_update" ON public.drug_batches;
DROP POLICY IF EXISTS "drug_batches_delete" ON public.drug_batches;

CREATE POLICY "drug_batches_select" ON public.drug_batches FOR SELECT
  USING (public.is_super_admin() OR puskesmas_id = public.get_user_puskesmas_id());
CREATE POLICY "drug_batches_insert" ON public.drug_batches FOR INSERT
  WITH CHECK (
    public.is_super_admin()
    OR (public.get_user_role() IN ('admin', 'apoteker') AND puskesmas_id = public.get_user_puskesmas_id())
  );
CREATE POLICY "drug_batches_update" ON public.drug_batches FOR UPDATE
  USING (
    public.is_super_admin()
    OR (public.get_user_role() IN ('admin', 'apoteker') AND puskesmas_id = public.get_user_puskesmas_id())
  );
CREATE POLICY "drug_batches_delete" ON public.drug_batches FOR DELETE
  USING (
    public.is_super_admin()
    OR (public.get_user_role() IN ('admin', 'apoteker') AND puskesmas_id = public.get_user_puskesmas_id())
  );

-- ============================================
-- 6. RPC HELPERS (AKTIVASI KATALOG & MUTASI BATCH)
-- ============================================
CREATE OR REPLACE FUNCTION public.activate_catalog_drug(
  p_catalog_id TEXT,
  p_buy_price NUMERIC DEFAULT 0,
  p_sell_price NUMERIC DEFAULT 0,
  p_initial_stock INTEGER DEFAULT 0,
  p_min_stock INTEGER DEFAULT 10,
  p_funding_source TEXT DEFAULT 'BLUD',
  p_expiry_date DATE DEFAULT NULL,
  p_batch_number TEXT DEFAULT NULL,
  p_puskesmas_id TEXT DEFAULT NULL
)
RETURNS TEXT AS $$
DECLARE
  v_caller_role TEXT;
  v_pkm TEXT;
  v_cat RECORD;
  v_drug_id TEXT;
  v_batch_no TEXT;
  v_stock INTEGER := GREATEST(COALESCE(p_initial_stock, 0), 0);
BEGIN
  v_caller_role := public.get_user_role();
  IF v_caller_role NOT IN ('super_admin', 'admin', 'apoteker') THEN
    RAISE EXCEPTION 'Tidak memiliki izin mengaktifkan obat ke Puskesmas';
  END IF;

  v_pkm := CASE
    WHEN v_caller_role = 'super_admin' AND NULLIF(trim(COALESCE(p_puskesmas_id, '')), '') IS NOT NULL
      THEN trim(p_puskesmas_id)
    ELSE public.get_user_puskesmas_id()
  END;

  IF v_pkm IS NULL THEN
    RAISE EXCEPTION 'Puskesmas wajib ditentukan';
  END IF;

  SELECT * INTO v_cat FROM public.drug_catalogs WHERE catalog_id = p_catalog_id AND is_active = true;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Item katalog obat tidak ditemukan atau tidak aktif';
  END IF;

  INSERT INTO public.drugs (
    puskesmas_id, catalog_id, name, generic_name, category,
    unit, buy_price, sell_price, stock, min_stock, expiry_date,
    manufacturer, funding_source, is_active
  ) VALUES (
    v_pkm, v_cat.catalog_id, v_cat.name, v_cat.generic_name, v_cat.category,
    v_cat.unit, COALESCE(p_buy_price, 0), COALESCE(p_sell_price, 0),
    v_stock, COALESCE(p_min_stock, 10), p_expiry_date,
    v_cat.manufacturer, COALESCE(NULLIF(p_funding_source, ''), 'BLUD'), true
  )
  ON CONFLICT (puskesmas_id, catalog_id) WHERE catalog_id IS NOT NULL
  DO UPDATE SET
    is_active = true,
    buy_price = COALESCE(p_buy_price, public.drugs.buy_price),
    sell_price = COALESCE(p_sell_price, public.drugs.sell_price),
    min_stock = COALESCE(p_min_stock, public.drugs.min_stock),
    funding_source = COALESCE(NULLIF(p_funding_source, ''), public.drugs.funding_source),
    stock = public.drugs.stock + v_stock,
    expiry_date = COALESCE(p_expiry_date, public.drugs.expiry_date)
  RETURNING drug_id INTO v_drug_id;

  IF v_stock > 0 THEN
    v_batch_no := COALESCE(NULLIF(trim(COALESCE(p_batch_number, '')), ''), 'INIT-' || to_char(now(), 'YYMMDDHH24MI'));

    INSERT INTO public.drug_batches (
      puskesmas_id, drug_id, batch_number, expiry_date,
      funding_source, qty_initial, qty_remaining, buy_price
    ) VALUES (
      v_pkm, v_drug_id, v_batch_no, p_expiry_date,
      COALESCE(NULLIF(p_funding_source, ''), 'BLUD'), v_stock, v_stock, COALESCE(p_buy_price, 0)
    )
    ON CONFLICT (puskesmas_id, drug_id, batch_number)
    DO UPDATE SET
      qty_initial = public.drug_batches.qty_initial + v_stock,
      qty_remaining = public.drug_batches.qty_remaining + v_stock,
      expiry_date = COALESCE(EXCLUDED.expiry_date, public.drug_batches.expiry_date);

    INSERT INTO public.drug_stock_logs (
      puskesmas_id, drug_id, change_type, quantity, reference, notes, created_by
    ) VALUES (
      v_pkm, v_drug_id, 'in', v_stock, v_batch_no,
      'Aktivasi dari katalog global (' || COALESCE(NULLIF(p_funding_source, ''), 'BLUD') || ')',
      auth.uid()
    );
  END IF;

  RETURN v_drug_id;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

CREATE OR REPLACE FUNCTION public.adjust_puskesmas_drug_stock(
  p_drug_id TEXT,
  p_change_type TEXT, -- 'in' | 'adjustment'
  p_quantity INTEGER,
  p_batch_number TEXT DEFAULT NULL,
  p_expiry_date DATE DEFAULT NULL,
  p_funding_source TEXT DEFAULT NULL,
  p_buy_price NUMERIC DEFAULT NULL,
  p_notes TEXT DEFAULT NULL,
  p_reference TEXT DEFAULT NULL
)
RETURNS INTEGER AS $$
DECLARE
  v_caller_role TEXT;
  v_drug RECORD;
  v_new_stock INTEGER;
  v_batch_no TEXT;
BEGIN
  v_caller_role := public.get_user_role();
  IF v_caller_role NOT IN ('super_admin', 'admin', 'apoteker') THEN
    RAISE EXCEPTION 'Tidak memiliki izin mengelola stok obat';
  END IF;

  SELECT * INTO v_drug FROM public.drugs WHERE drug_id = p_drug_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Obat tidak ditemukan';
  END IF;

  IF v_caller_role <> 'super_admin' AND v_drug.puskesmas_id IS DISTINCT FROM public.get_user_puskesmas_id() THEN
    RAISE EXCEPTION 'Tidak dapat mengubah stok obat Puskesmas lain';
  END IF;

  IF p_change_type = 'in' THEN
    IF COALESCE(p_quantity, 0) <= 0 THEN
      RAISE EXCEPTION 'Jumlah stok masuk harus lebih dari 0';
    END IF;
    v_new_stock := COALESCE(v_drug.stock, 0) + p_quantity;
    v_batch_no := COALESCE(NULLIF(trim(COALESCE(p_batch_number, '')), ''), 'IN-' || to_char(now(), 'YYMMDDHH24MI'));

    INSERT INTO public.drug_batches (
      puskesmas_id, drug_id, batch_number, expiry_date,
      funding_source, qty_initial, qty_remaining, buy_price
    ) VALUES (
      v_drug.puskesmas_id, p_drug_id, v_batch_no, p_expiry_date,
      COALESCE(NULLIF(p_funding_source, ''), v_drug.funding_source, 'BLUD'),
      p_quantity, p_quantity, COALESCE(p_buy_price, v_drug.buy_price, 0)
    )
    ON CONFLICT (puskesmas_id, drug_id, batch_number)
    DO UPDATE SET
      qty_initial = public.drug_batches.qty_initial + p_quantity,
      qty_remaining = public.drug_batches.qty_remaining + p_quantity,
      expiry_date = COALESCE(EXCLUDED.expiry_date, public.drug_batches.expiry_date),
      funding_source = COALESCE(EXCLUDED.funding_source, public.drug_batches.funding_source);

    UPDATE public.drugs
    SET
      stock = v_new_stock,
      buy_price = COALESCE(p_buy_price, buy_price),
      funding_source = COALESCE(NULLIF(p_funding_source, ''), funding_source),
      expiry_date = CASE
        WHEN expiry_date IS NULL THEN p_expiry_date
        WHEN p_expiry_date IS NULL THEN expiry_date
        ELSE LEAST(expiry_date, p_expiry_date)
      END
    WHERE drug_id = p_drug_id;

    INSERT INTO public.drug_stock_logs (
      puskesmas_id, drug_id, change_type, quantity, reference, notes, created_by
    ) VALUES (
      v_drug.puskesmas_id, p_drug_id, 'in', p_quantity,
      COALESCE(NULLIF(p_reference, ''), v_batch_no),
      COALESCE(NULLIF(p_notes, ''), 'Penerimaan stok (' || COALESCE(NULLIF(p_funding_source, ''), v_drug.funding_source, 'BLUD') || ')'),
      auth.uid()
    );
  ELSIF p_change_type = 'adjustment' THEN
    IF p_quantity IS NULL OR p_quantity < 0 THEN
      RAISE EXCEPTION 'Stok penyesuaian tidak boleh negatif';
    END IF;
    v_new_stock := p_quantity;

    UPDATE public.drugs
    SET stock = v_new_stock
    WHERE drug_id = p_drug_id;

    INSERT INTO public.drug_stock_logs (
      puskesmas_id, drug_id, change_type, quantity, reference, notes, created_by
    ) VALUES (
      v_drug.puskesmas_id, p_drug_id, 'adjustment', v_new_stock - COALESCE(v_drug.stock, 0),
      COALESCE(NULLIF(p_reference, ''), 'STOK-OPNAME'),
      COALESCE(NULLIF(p_notes, ''), 'Penyesuaian stok manual'),
      auth.uid()
    );
  ELSE
    RAISE EXCEPTION 'Tipe mutasi tidak valid: %', p_change_type;
  END IF;

  RETURN v_new_stock;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

GRANT EXECUTE ON FUNCTION public.activate_catalog_drug(TEXT, NUMERIC, NUMERIC, INTEGER, INTEGER, TEXT, DATE, TEXT, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.adjust_puskesmas_drug_stock(TEXT, TEXT, INTEGER, TEXT, DATE, TEXT, NUMERIC, TEXT, TEXT) TO authenticated;
