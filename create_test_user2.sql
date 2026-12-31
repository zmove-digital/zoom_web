INSERT INTO auth.users (id, email, encrypted_password, email_confirmed_at, created_at, updated_at, raw_app_meta_data, raw_user_meta_data, is_super_admin, role)
VALUES (
  '22222222-2222-4222-8222-222222222222',
  'test2@staging.com',
  'test',
  now(),
  now(),
  now(),
  '{"provider":"email","providers":["email"]}',
  '{}',
  false,
  'authenticated'
)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.profiles (id, email, trial_started_at, subscription_status, updated_at, created_at)
VALUES (
  '22222222-2222-4222-8222-222222222222',
  'test2@staging.com',
  now(),
  'trial',
  now(),
  now()
)
ON CONFLICT (id) DO NOTHING;