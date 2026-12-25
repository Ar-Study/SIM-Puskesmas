-- Migration: Realtime & Public Queue Display RPC
-- =============================================
-- Memungkinkan tampilan antrian publik (/antrian) membaca daftar antrian hari ini
-- per Puskesmas tanpa login, serta menerima update Realtime dari queue_numbers
-- tanpa mengekspos data sensitif pasien (NIK, alamat, telepon, rekam medis).
-- Catatan: puskesmas_id bertipe TEXT sesuai 008_multi_tenant_puskesmas.sql dan 010_public_apm_rpc.sql.

-- 1. RPC untuk menampilkan daftar antrian publik per Puskesmas & tanggal
CREATE OR REPLACE FUNCTION public.get_public_queue_display(
  p_puskesmas_id TEXT,
  p_queue_date DATE DEFAULT CURRENT_DATE
)
RETURNS TABLE (
  id INTEGER,
  queue_number TEXT,
  status TEXT,
  called_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ,
  clinic_id TEXT,
  clinic_name TEXT,
  patient_name TEXT,
  call_times INTEGER
) AS $$
  SELECT
    q.id,
    q.queue_number,
    q.status,
    q.called_at,
    q.created_at,
    q.clinic_id,
    c.name AS clinic_name,
    p.full_name AS patient_name,
    COALESCE(v.call_times, 0) AS call_times
  FROM public.queue_numbers q
  LEFT JOIN public.clinics c ON c.clinic_id = q.clinic_id
  LEFT JOIN public.patients p ON p.patient_id = q.patient_id
  LEFT JOIN public.patient_visitations v ON v.visit_id = q.visit_id
  WHERE q.puskesmas_id = p_puskesmas_id
    AND q.queue_date = p_queue_date
  ORDER BY q.called_at DESC NULLS LAST, q.created_at ASC;
$$ LANGUAGE sql SECURITY DEFINER STABLE SET search_path = public;

GRANT EXECUTE ON FUNCTION public.get_public_queue_display(TEXT, DATE) TO anon, authenticated;

-- 2. Aktifkan Supabase Realtime untuk tabel public.queue_numbers secara aman
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime'
      AND schemaname = 'public'
      AND tablename = 'queue_numbers'
  ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.queue_numbers;
  END IF;
END $$;

-- 3. Policy SELECT anon pada queue_numbers khusus antrian hari ini untuk event Realtime
DROP POLICY IF EXISTS "queue_anon_realtime_select" ON public.queue_numbers;
CREATE POLICY "queue_anon_realtime_select" ON public.queue_numbers
  FOR SELECT
  TO anon
  USING (queue_date = CURRENT_DATE);
