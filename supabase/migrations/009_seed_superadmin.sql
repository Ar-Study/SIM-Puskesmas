-- Migration: Seed Super Admin Account
-- =============================================
-- Membuat akun Super Admin default (idempotent):
--   Email    : superadmin@smarthealth.com
--   Password : superadmin123
--   Role     : super_admin
--   Puskesmas: NULL (akses seluruh Puskesmas)

DO $$
DECLARE
  v_email TEXT := 'superadmin@smarthealth.com';
  v_password TEXT := 'superadmin123';
  v_full_name TEXT := 'Super Admin SMARTHEALTH';
  v_user_id UUID;
BEGIN
  SELECT id INTO v_user_id FROM auth.users WHERE lower(email) = lower(v_email) LIMIT 1;

  IF v_user_id IS NULL THEN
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
      extensions.crypt(v_password, extensions.gen_salt('bf')),
      now(),
      '',
      '',
      '',
      '',
      jsonb_build_object('provider', 'email', 'providers', ARRAY['email']),
      jsonb_build_object('full_name', v_full_name, 'role', 'super_admin'),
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
  END IF;

  INSERT INTO public.profiles (id, full_name, email, role, puskesmas_id, is_active)
  VALUES (v_user_id, v_full_name, v_email, 'super_admin', NULL, true)
  ON CONFLICT (id) DO UPDATE SET
    full_name = EXCLUDED.full_name,
    email = EXCLUDED.email,
    role = 'super_admin',
    puskesmas_id = NULL,
    is_active = true,
    updated_at = now();
END $$;
