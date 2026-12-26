-- Migration: Seed 200 Realistic Indonesian Dummy Patients
-- =======================================================
-- Idempotent: aman dijalankan berulang kali (ON CONFLICT DO NOTHING).
-- Mengisi 200 pasien dummy ke tabel public.patients untuk Puskesmas aktif pertama
-- (prioritas PKM-DEFAULT jika tersedia).

DO $$
DECLARE
  v_puskesmas_id TEXT;
  v_payor_umum TEXT;
  v_payor_bpjs TEXT;
  v_i INTEGER;
  v_gender TEXT;
  v_first_names_l TEXT[] := ARRAY[
    'Ahmad','Budi','Cahyo','Dedi','Eko','Fajar','Gilang','Hendra','Irfan','Joko',
    'Kurniawan','Lukman','Mulyono','Nugroho','Oki','Prasetyo','Rizki','Santoso','Taufik','Wahyu',
    'Agus','Bambang','Dimas','Feri','Gunawan','Hadi','Imam','Kiki','Maulana','Rendra'
  ];
  v_first_names_p TEXT[] := ARRAY[
    'Ayu','Bunga','Citra','Dewi','Eka','Fitri','Gita','Hani','Indah','Kartika',
    'Lestari','Maya','Nadia','Oktavia','Putri','Ratna','Siti','Tri','Utami','Wulan',
    'Anisa','Dian','Fadilla','Intan','Melati','Novi','Rahma','Sari','Tia','Yulia'
  ];
  v_last_names TEXT[] := ARRAY[
    'Pratama','Saputra','Wijaya','Susanto','Hidayat','Kusuma','Permana','Nugraha','Setiawan','Ramadhan',
    'Utomo','Wibowo','Mahendra','Kurnia','Hartono','Suryadi','Purnomo','Gunawan','Santosa','Yulianto',
    'Sari','Lestari','Handayani','Rahayu','Puspita','Wulandari','Anggraini','Mulyani','Susanti','Khasanah'
  ];
  v_streets TEXT[] := ARRAY[
    'Jl. Merdeka','Jl. Sudirman','Jl. Ahmad Yani','Jl. Diponegoro','Jl. Gatot Subroto',
    'Jl. Melati','Jl. Mawar','Jl. Kenanga','Jl. Dahlia','Jl. Anggrek',
    'Jl. Veteran','Jl. Pahlawan','Jl. Pemuda','Jl. Kartini','Jl. Imam Bonjol'
  ];
  v_villages TEXT[] := ARRAY[
    'Sukamaju','Karanganyar','Sidoarjo','Mekarjaya','Cempaka Putih',
    'Harapan Baru','Tanjung Sari','Sumber Rejo','Karya Mulya','Bina Karya'
  ];
  v_districts TEXT[] := ARRAY[
    'Kebayoran Baru','Cilandak','Tebet','Menteng','Kemayoran',
    'Sukasari','Coblong','Lowokwaru','Gubeng','Banyumanik'
  ];
  v_cities TEXT[] := ARRAY[
    'Jakarta Selatan','Jakarta Pusat','Bandung','Semarang','Surabaya',
    'Yogyakarta','Malang','Bogor','Depok','Bekasi'
  ];
  v_blood_types TEXT[] := ARRAY['A','B','AB','O'];
  v_religions TEXT[] := ARRAY['Islam','Kristen','Katolik','Hindu','Buddha'];
  v_marital TEXT[] := ARRAY['Belum Menikah','Menikah','Cerai Hidup','Cerai Mati'];
  v_occupations TEXT[] := ARRAY[
    'Wiraswasta','Karyawan Swasta','PNS','Pelajar/Mahasiswa','Ibu Rumah Tangga',
    'Petani','Pedagang','Guru','Buruh','Pensiunan'
  ];
  v_full_name TEXT;
  v_dob DATE;
  v_nik TEXT;
  v_no_rm TEXT;
  v_patient_id TEXT;
  v_payor_id TEXT;
  v_ins_no TEXT;
  v_phone TEXT;
  v_emg_name TEXT;
  v_emg_phone TEXT;
BEGIN
  -- Pilih PKM-DEFAULT jika ada, fallback ke Puskesmas aktif pertama
  SELECT puskesmas_id INTO v_puskesmas_id
  FROM public.puskesmas
  WHERE is_active = true
  ORDER BY CASE WHEN puskesmas_id = 'PKM-DEFAULT' THEN 0 ELSE 1 END, created_at ASC
  LIMIT 1;

  IF v_puskesmas_id IS NULL THEN
    RAISE EXCEPTION 'Tidak ada Puskesmas aktif di tabel public.puskesmas';
  END IF;

  -- Lookup payor_id yang tersedia
  SELECT payor_id INTO v_payor_umum FROM public.payors WHERE payor_id ILIKE '%UMUM%' OR name ILIKE '%Umum%' LIMIT 1;
  SELECT payor_id INTO v_payor_bpjs FROM public.payors WHERE payor_id ILIKE '%BPJS%' OR name ILIKE '%BPJS%' LIMIT 1;

  FOR v_i IN 1..200 LOOP
    v_gender := CASE WHEN v_i % 2 = 1 THEN 'L' ELSE 'P' END;

    IF v_gender = 'L' THEN
      v_full_name :=
        v_first_names_l[((v_i - 1) % array_length(v_first_names_l, 1)) + 1]
        || ' ' ||
        v_last_names[(((v_i * 7) - 1) % array_length(v_last_names, 1)) + 1];
    ELSE
      v_full_name :=
        v_first_names_p[((v_i - 1) % array_length(v_first_names_p, 1)) + 1]
        || ' ' ||
        v_last_names[(((v_i * 11) - 1) % array_length(v_last_names, 1)) + 1];
    END IF;

    v_dob := DATE '1955-01-01' + ((v_i * 107) % 23000);
    v_patient_id := 'PAS-DMY-' || lpad(v_i::text, 3, '0');
    v_no_rm := 'RM-26' || lpad(v_i::text, 4, '0');
    -- 16-digit unique NIK (prefix 3273 + DDMMYY + 6-digit seq)
    v_nik := '3273' || to_char(v_dob, 'DDMMYY') || lpad((100000 + v_i)::text, 6, '0');
    v_phone := '0812' || lpad((34000000 + v_i * 137)::text, 8, '0');
    v_emg_name := 'Keluarga ' || split_part(v_full_name, ' ', 1);
    v_emg_phone := '0813' || lpad((56000000 + v_i * 149)::text, 8, '0');

    -- ~60% BPJS, ~40% Umum
    IF v_i % 5 IN (1, 2, 3) AND v_payor_bpjs IS NOT NULL THEN
      v_payor_id := v_payor_bpjs;
      v_ins_no := '0002' || lpad((100000000 + v_i * 79)::text, 9, '0');
    ELSE
      v_payor_id := COALESCE(v_payor_umum, v_payor_bpjs);
      v_ins_no := NULL;
    END IF;

    INSERT INTO public.patients (
      patient_id,
      puskesmas_id,
      no_rm,
      full_name,
      gender,
      date_of_birth,
      nik,
      phone,
      address,
      rt,
      rw,
      village,
      district,
      city,
      province,
      blood_type,
      religion,
      marital_status,
      occupation,
      emergency_contact_name,
      emergency_contact_phone,
      insurance_number,
      payor_id
    ) VALUES (
      v_patient_id,
      v_puskesmas_id,
      v_no_rm,
      v_full_name,
      v_gender,
      v_dob,
      v_nik,
      v_phone,
      v_streets[((v_i - 1) % array_length(v_streets, 1)) + 1] || ' No. ' || ((v_i % 120) + 1),
      lpad(((v_i % 12) + 1)::text, 3, '0'),
      lpad(((v_i % 8) + 1)::text, 3, '0'),
      v_villages[((v_i - 1) % array_length(v_villages, 1)) + 1],
      v_districts[((v_i - 1) % array_length(v_districts, 1)) + 1],
      v_cities[((v_i - 1) % array_length(v_cities, 1)) + 1],
      'Jawa',
      v_blood_types[((v_i - 1) % array_length(v_blood_types, 1)) + 1],
      v_religions[((v_i - 1) % array_length(v_religions, 1)) + 1],
      v_marital[((v_i - 1) % array_length(v_marital, 1)) + 1],
      v_occupations[((v_i - 1) % array_length(v_occupations, 1)) + 1],
      v_emg_name,
      v_emg_phone,
      v_ins_no,
      v_payor_id
    )
    ON CONFLICT DO NOTHING;
  END LOOP;
END $$;
