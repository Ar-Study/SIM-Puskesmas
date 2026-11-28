-- Migration: Hybrid Tariff Architecture (Global Catalog + Per-Puskesmas Tariffs)
-- =============================================
-- 1. `tariff_catalogs` (GLOBAL) : Standar tindakan & tarif Perda dikelola Super Admin.
-- 2. `tariffs` (PER PUSKESMAS)  : Tarif aktif & harga per poli/tenant (bisa ambil dari katalog atau tarif lokal).

-- ============================================
-- 1. KATALOG TARIF GLOBAL
-- ============================================
CREATE TABLE IF NOT EXISTS public.tariff_catalogs (
  catalog_id TEXT PRIMARY KEY DEFAULT ('CAT-TRF-' || upper(substr(md5(random()::text), 1, 6))),
  code TEXT UNIQUE,
  category TEXT NOT NULL DEFAULT 'Konsultasi',
  name TEXT NOT NULL,
  description TEXT,
  default_price NUMERIC DEFAULT 0,
  default_clinic_name TEXT, -- e.g. 'Poli Umum', 'Poli Gigi', 'Laboratorium', 'Pelayanan KB', or NULL
  is_active BOOLEAN DEFAULT true,
  created_at TIMESTAMPTZ DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_tariff_catalogs_category ON public.tariff_catalogs(category);
CREATE INDEX IF NOT EXISTS idx_tariff_catalogs_name ON public.tariff_catalogs(name);

-- ============================================
-- 2. PERKAYA TABEL TARIFFS (PER PUSKESMAS)
-- ============================================
ALTER TABLE public.tariffs
  ADD COLUMN IF NOT EXISTS catalog_id TEXT REFERENCES public.tariff_catalogs(catalog_id) ON DELETE SET NULL;

DROP INDEX IF EXISTS public.idx_tariffs_pkm_catalog_unique;
CREATE UNIQUE INDEX idx_tariffs_pkm_catalog_unique
  ON public.tariffs (puskesmas_id, catalog_id)
  WHERE catalog_id IS NOT NULL;

-- ============================================
-- 3. SEED KATALOG TARIF STANDAR & LINK DATA EKSISTING
-- ============================================
INSERT INTO public.tariff_catalogs (catalog_id, code, category, name, default_price, default_clinic_name) VALUES
  ('CAT-TRF-001', 'TRF-001', 'Konsultasi', 'Konsultasi Dokter Umum', 25000, 'Poli Umum'),
  ('CAT-TRF-002', 'TRF-002', 'Konsultasi', 'Konsultasi Dokter Spesialis', 50000, NULL),
  ('CAT-TRF-003', 'TRF-003', 'Konsultasi', 'Konsultasi Dokter Gigi', 30000, 'Poli Gigi'),
  ('CAT-TRF-004', 'TRF-004', 'Tindakan', 'Tambal Gigi', 75000, 'Poli Gigi'),
  ('CAT-TRF-005', 'TRF-005', 'Tindakan', 'Scaling Gigi', 100000, 'Poli Gigi'),
  ('CAT-TRF-006', 'TRF-006', 'Tindakan', 'Ekstraksi Gigi', 100000, 'Poli Gigi'),
  ('CAT-TRF-007', 'TRF-007', 'Tindakan', 'Injeksi/Intravena', 10000, NULL),
  ('CAT-TRF-008', 'TRF-008', 'Tindakan', 'Nebulisasi', 25000, NULL),
  ('CAT-TRF-009', 'TRF-009', 'Tindakan', 'Pemasangan Infus', 35000, NULL),
  ('CAT-TRF-010', 'TRF-010', 'Tindakan', 'Penjahitan Luka', 75000, NULL),
  ('CAT-TRF-011', 'TRF-011', 'Tindakan', 'Pemasangan IUD', 150000, 'Pelayanan KB'),
  ('CAT-TRF-012', 'TRF-012', 'Tindakan', 'Pemasangan Implant', 200000, 'Pelayanan KB'),
  ('CAT-TRF-013', 'TRF-013', 'Laboratorium', 'Pemeriksaan Darah Lengkap', 30000, 'Laboratorium'),
  ('CAT-TRF-014', 'TRF-014', 'Laboratorium', 'Pemeriksaan Urine Lengkap', 20000, 'Laboratorium'),
  ('CAT-TRF-015', 'TRF-015', 'Laboratorium', 'Gula Darah Sewaktu', 15000, 'Laboratorium'),
  ('CAT-TRF-016', 'TRF-016', 'Laboratorium', 'Cholesterol Total', 20000, 'Laboratorium'),
  ('CAT-TRF-017', 'TRF-017', 'Laboratorium', 'Pemeriksaan HB', 10000, 'Laboratorium'),
  ('CAT-TRF-018', 'TRF-018', 'Laboratorium', 'Profil Lipid', 35000, 'Laboratorium'),
  ('CAT-TRF-019', 'TRF-019', 'Laboratorium', 'Pemeriksaan Fungsi Hati', 40000, 'Laboratorium'),
  ('CAT-TRF-020', 'TRF-020', 'Laboratorium', 'Pemeriksaan Fungsi Ginjal', 40000, 'Laboratorium'),
  ('CAT-TRF-021', 'TRF-021', 'Visite Dokter', 'Visite Dokter', 25000, NULL)
ON CONFLICT (catalog_id) DO NOTHING;

-- Tautkan tarif eksisting ke katalog global berdasarkan nama
UPDATE public.tariffs t
SET catalog_id = c.catalog_id
FROM public.tariff_catalogs c
WHERE t.catalog_id IS NULL
  AND lower(trim(t.name)) = lower(trim(c.name));

-- ============================================
-- 4. RLS POLICIES
-- ============================================
ALTER TABLE public.tariff_catalogs ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "tariff_catalogs_select" ON public.tariff_catalogs;
DROP POLICY IF EXISTS "tariff_catalogs_manage" ON public.tariff_catalogs;

CREATE POLICY "tariff_catalogs_select" ON public.tariff_catalogs FOR SELECT
  USING (auth.role() = 'authenticated');
CREATE POLICY "tariff_catalogs_manage" ON public.tariff_catalogs FOR ALL
  USING (public.is_super_admin()) WITH CHECK (public.is_super_admin());

-- ============================================
-- 5. RPC HELPERS
-- ============================================

-- Aktivasi 1 tarif dari katalog global ke Puskesmas
CREATE OR REPLACE FUNCTION public.activate_catalog_tariff(
  p_catalog_id TEXT,
  p_price NUMERIC DEFAULT NULL,
  p_clinic_id TEXT DEFAULT NULL,
  p_puskesmas_id TEXT DEFAULT NULL
)
RETURNS TEXT AS $$
DECLARE
  v_caller_role TEXT;
  v_pkm TEXT;
  v_cat RECORD;
  v_clinic_id TEXT;
  v_tariff_id TEXT;
BEGIN
  v_caller_role := public.get_user_role();
  IF v_caller_role NOT IN ('super_admin', 'admin') THEN
    RAISE EXCEPTION 'Tidak memiliki izin mengaktifkan tarif ke Puskesmas';
  END IF;

  v_pkm := CASE
    WHEN v_caller_role = 'super_admin' AND NULLIF(trim(COALESCE(p_puskesmas_id, '')), '') IS NOT NULL
      THEN trim(p_puskesmas_id)
    ELSE public.get_user_puskesmas_id()
  END;

  IF v_pkm IS NULL THEN
    RAISE EXCEPTION 'Puskesmas wajib ditentukan';
  END IF;

  SELECT * INTO v_cat FROM public.tariff_catalogs WHERE catalog_id = p_catalog_id AND is_active = true;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Item katalog tarif tidak ditemukan atau tidak aktif';
  END IF;

  v_clinic_id := NULLIF(trim(COALESCE(p_clinic_id, '')), '');
  IF v_clinic_id IS NULL AND v_cat.default_clinic_name IS NOT NULL THEN
    SELECT clinic_id INTO v_clinic_id
    FROM public.clinics
    WHERE puskesmas_id = v_pkm
      AND lower(trim(name)) = lower(trim(v_cat.default_clinic_name))
    LIMIT 1;
  END IF;

  INSERT INTO public.tariffs (
    puskesmas_id, catalog_id, category, name, description, price, clinic_id, is_active
  ) VALUES (
    v_pkm, v_cat.catalog_id, v_cat.category, v_cat.name, v_cat.description,
    COALESCE(p_price, v_cat.default_price, 0), v_clinic_id, true
  )
  ON CONFLICT (puskesmas_id, catalog_id) WHERE catalog_id IS NOT NULL
  DO UPDATE SET
    price = COALESCE(p_price, public.tariffs.price),
    clinic_id = COALESCE(v_clinic_id, public.tariffs.clinic_id),
    is_active = true
  RETURNING tariff_id INTO v_tariff_id;

  RETURN v_tariff_id;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Seed seluruh tarif katalog standar ke Puskesmas (dengan pemetaan poli otomatis)
CREATE OR REPLACE FUNCTION public.seed_default_puskesmas_tariffs(p_puskesmas_id TEXT)
RETURNS INTEGER AS $$
DECLARE
  v_caller_role TEXT;
  v_count INTEGER := 0;
BEGIN
  v_caller_role := public.get_user_role();
  IF v_caller_role NOT IN ('super_admin', 'admin') THEN
    RAISE EXCEPTION 'Tidak memiliki izin melakukan seed tarif';
  END IF;
  IF v_caller_role = 'admin' AND p_puskesmas_id IS DISTINCT FROM public.get_user_puskesmas_id() THEN
    RAISE EXCEPTION 'Admin hanya dapat mengisi tarif untuk Puskesmasnya sendiri';
  END IF;

  INSERT INTO public.tariffs (
    puskesmas_id, catalog_id, category, name, description, price, clinic_id, is_active
  )
  SELECT
    p_puskesmas_id,
    tc.catalog_id,
    tc.category,
    tc.name,
    tc.description,
    tc.default_price,
    (
      SELECT c.clinic_id
      FROM public.clinics c
      WHERE c.puskesmas_id = p_puskesmas_id
        AND tc.default_clinic_name IS NOT NULL
        AND lower(trim(c.name)) = lower(trim(tc.default_clinic_name))
      LIMIT 1
    ),
    true
  FROM public.tariff_catalogs tc
  WHERE tc.is_active = true
    AND NOT EXISTS (
      SELECT 1 FROM public.tariffs t
      WHERE t.puskesmas_id = p_puskesmas_id AND t.catalog_id = tc.catalog_id
    );

  GET DIAGNOSTICS v_count = ROW_COUNT;
  RETURN v_count;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Backfill otomatis untuk Puskesmas aktif yang belum punya tarif sama sekali
INSERT INTO public.tariffs (
  puskesmas_id, catalog_id, category, name, description, price, clinic_id, is_active
)
SELECT
  p.puskesmas_id,
  tc.catalog_id,
  tc.category,
  tc.name,
  tc.description,
  tc.default_price,
  (
    SELECT c.clinic_id
    FROM public.clinics c
    WHERE c.puskesmas_id = p.puskesmas_id
      AND tc.default_clinic_name IS NOT NULL
      AND lower(trim(c.name)) = lower(trim(tc.default_clinic_name))
    LIMIT 1
  ),
  true
FROM public.puskesmas p
CROSS JOIN public.tariff_catalogs tc
WHERE p.is_active = true
  AND tc.is_active = true
  AND NOT EXISTS (SELECT 1 FROM public.tariffs existing WHERE existing.puskesmas_id = p.puskesmas_id);

GRANT EXECUTE ON FUNCTION public.activate_catalog_tariff(TEXT, NUMERIC, TEXT, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.seed_default_puskesmas_tariffs(TEXT) TO authenticated;
