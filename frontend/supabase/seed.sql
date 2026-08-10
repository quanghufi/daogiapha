-- Deterministic local-only fixtures for pgTAP and browser tests.
-- Never replace these example.test identities or their local-only password
-- with production credentials.

BEGIN;

INSERT INTO public.people (
  id,
  handle,
  display_name,
  first_name,
  surname,
  gender,
  generation,
  chi,
  birth_date,
  birth_year,
  birth_place,
  death_date,
  death_year,
  death_place,
  death_lunar,
  is_living,
  is_patrilineal,
  phone,
  email,
  zalo,
  facebook,
  address,
  hometown,
  occupation,
  biography,
  notes,
  privacy_level,
  created_at,
  updated_at
)
VALUES
  (
    '10000000-0000-0000-0000-000000000001',
    'test-public-root',
    'Public Root',
    'Root',
    'Test',
    1,
    1,
    1,
    '1940-01-15',
    1940,
    'Test Village',
    '2020-08-20',
    2020,
    'Test City',
    '02/07',
    false,
    true,
    '0900000001',
    'public-root@example.test',
    'public-root-zalo',
    'https://example.test/public-root',
    '1 Test Lane',
    'Test Village',
    'Founder',
    'Public root fixture',
    'public notes',
    0,
    '2026-01-01 00:00:00+00',
    '2026-01-01 00:00:00+00'
  ),
  (
    '10000000-0000-0000-0000-000000000002',
    'test-public-spouse',
    'Public Spouse',
    'Spouse',
    'Test',
    2,
    1,
    1,
    '1942-02-18',
    1942,
    'Test Village',
    NULL,
    NULL,
    NULL,
    NULL,
    true,
    false,
    NULL,
    NULL,
    NULL,
    NULL,
    NULL,
    'Test Village',
    NULL,
    NULL,
    NULL,
    0,
    '2026-01-01 00:00:00+00',
    '2026-01-01 00:00:00+00'
  ),
  (
    '10000000-0000-0000-0000-000000000003',
    'test-scoped-root',
    'Scoped Root',
    'Scoped Root',
    'Test',
    1,
    2,
    1,
    '1970-03-10',
    1970,
    'Test Village',
    NULL,
    NULL,
    NULL,
    NULL,
    true,
    true,
    '0900000003',
    'scoped-root@example.test',
    'scoped-root-zalo',
    'https://example.test/scoped-root',
    '3 Test Lane',
    'Test Village',
    'Engineer',
    'Scoped editor root fixture',
    'member notes',
    1,
    '2026-01-01 00:00:00+00',
    '2026-01-01 00:00:00+00'
  ),
  (
    '10000000-0000-0000-0000-000000000004',
    'test-linked-private',
    'Linked Private Person',
    'Linked Private',
    'Test',
    1,
    3,
    1,
    '1995-04-12',
    1995,
    'Test Village',
    '2025-01-09',
    2025,
    'Test City',
    '10/12',
    false,
    true,
    '0900000004',
    'linked-private@example.test',
    'linked-private-zalo',
    'https://example.test/linked-private',
    '4 Test Lane',
    'Test Village',
    'Teacher',
    'Linked private fixture',
    'private linked notes',
    2,
    '2026-01-01 00:00:00+00',
    '2026-01-01 00:00:00+00'
  ),
  (
    '10000000-0000-0000-0000-000000000005',
    'test-outside-private',
    'Outside Private Person',
    'Outside Private',
    'Test',
    1,
    1,
    2,
    '1980-05-20',
    1980,
    'Other Village',
    NULL,
    NULL,
    NULL,
    NULL,
    true,
    true,
    '0900000005',
    'outside-private@example.test',
    'outside-private-zalo',
    'https://example.test/outside-private',
    '5 Test Lane',
    'Other Village',
    'Doctor',
    'Outside subtree fixture',
    'outside private notes',
    2,
    '2026-01-01 00:00:00+00',
    '2026-01-01 00:00:00+00'
  )
ON CONFLICT (id) DO UPDATE SET
  handle = EXCLUDED.handle,
  display_name = EXCLUDED.display_name,
  first_name = EXCLUDED.first_name,
  surname = EXCLUDED.surname,
  gender = EXCLUDED.gender,
  generation = EXCLUDED.generation,
  chi = EXCLUDED.chi,
  birth_date = EXCLUDED.birth_date,
  birth_year = EXCLUDED.birth_year,
  birth_place = EXCLUDED.birth_place,
  death_date = EXCLUDED.death_date,
  death_year = EXCLUDED.death_year,
  death_place = EXCLUDED.death_place,
  death_lunar = EXCLUDED.death_lunar,
  is_living = EXCLUDED.is_living,
  is_patrilineal = EXCLUDED.is_patrilineal,
  phone = EXCLUDED.phone,
  email = EXCLUDED.email,
  zalo = EXCLUDED.zalo,
  facebook = EXCLUDED.facebook,
  address = EXCLUDED.address,
  hometown = EXCLUDED.hometown,
  occupation = EXCLUDED.occupation,
  biography = EXCLUDED.biography,
  notes = EXCLUDED.notes,
  privacy_level = EXCLUDED.privacy_level,
  created_at = EXCLUDED.created_at,
  updated_at = EXCLUDED.updated_at;

INSERT INTO public.families (
  id,
  handle,
  father_id,
  mother_id,
  sort_order,
  created_at,
  updated_at
)
VALUES
  (
    '40000000-0000-0000-0000-000000000001',
    'test-root-family',
    '10000000-0000-0000-0000-000000000001',
    '10000000-0000-0000-0000-000000000002',
    1,
    '2026-01-01 00:00:00+00',
    '2026-01-01 00:00:00+00'
  ),
  (
    '40000000-0000-0000-0000-000000000002',
    'test-scoped-family',
    '10000000-0000-0000-0000-000000000003',
    NULL,
    1,
    '2026-01-01 00:00:00+00',
    '2026-01-01 00:00:00+00'
  )
ON CONFLICT (id) DO UPDATE SET
  handle = EXCLUDED.handle,
  father_id = EXCLUDED.father_id,
  mother_id = EXCLUDED.mother_id,
  sort_order = EXCLUDED.sort_order,
  created_at = EXCLUDED.created_at,
  updated_at = EXCLUDED.updated_at;

INSERT INTO public.children (
  id,
  family_id,
  person_id,
  sort_order,
  created_at
)
VALUES
  (
    '50000000-0000-0000-0000-000000000001',
    '40000000-0000-0000-0000-000000000001',
    '10000000-0000-0000-0000-000000000003',
    1,
    '2026-01-01 00:00:00+00'
  ),
  (
    '50000000-0000-0000-0000-000000000002',
    '40000000-0000-0000-0000-000000000002',
    '10000000-0000-0000-0000-000000000004',
    1,
    '2026-01-01 00:00:00+00'
  )
ON CONFLICT (id) DO UPDATE SET
  family_id = EXCLUDED.family_id,
  person_id = EXCLUDED.person_id,
  sort_order = EXCLUDED.sort_order,
  created_at = EXCLUDED.created_at;

-- Anonymous access is represented by the database `anon` role and has no auth row.
-- These local-only accounts share a deterministic password so Playwright can
-- exercise the viewer/editor/admin routes after `pnpm db:reset`. Never reuse
-- this password outside the local Supabase stack.
INSERT INTO auth.users (id, email, encrypted_password, email_confirmed_at, raw_user_meta_data)
VALUES
  ('20000000-0000-0000-0000-000000000001', 'viewer@example.test', '$2b$10$7x7bxxpO2YnPy2CfujFMFeLQuwO.R4SJg/6gI4w5f7.Ifnr8w4qrK', '2026-01-01 00:00:00+00', '{"full_name":"Viewer Test"}'::jsonb),
  ('20000000-0000-0000-0000-000000000002', 'linked-viewer@example.test', '$2b$10$7x7bxxpO2YnPy2CfujFMFeLQuwO.R4SJg/6gI4w5f7.Ifnr8w4qrK', '2026-01-01 00:00:00+00', '{"full_name":"Linked Viewer Test"}'::jsonb),
  ('20000000-0000-0000-0000-000000000003', 'scoped-editor@example.test', '$2b$10$7x7bxxpO2YnPy2CfujFMFeLQuwO.R4SJg/6gI4w5f7.Ifnr8w4qrK', '2026-01-01 00:00:00+00', '{"full_name":"Scoped Editor Test"}'::jsonb),
  ('20000000-0000-0000-0000-000000000004', 'global-editor@example.test', '$2b$10$7x7bxxpO2YnPy2CfujFMFeLQuwO.R4SJg/6gI4w5f7.Ifnr8w4qrK', '2026-01-01 00:00:00+00', '{"full_name":"Global Editor Test"}'::jsonb),
  ('20000000-0000-0000-0000-000000000005', 'admin@example.test', '$2b$10$7x7bxxpO2YnPy2CfujFMFeLQuwO.R4SJg/6gI4w5f7.Ifnr8w4qrK', '2026-01-01 00:00:00+00', '{"full_name":"Admin Test"}'::jsonb),
  ('20000000-0000-0000-0000-000000000006', 'unverified@example.test', '$2b$10$7x7bxxpO2YnPy2CfujFMFeLQuwO.R4SJg/6gI4w5f7.Ifnr8w4qrK', '2026-01-01 00:00:00+00', '{"full_name":"Unverified Test"}'::jsonb),
  ('20000000-0000-0000-0000-000000000007', 'suspended@example.test', '$2b$10$7x7bxxpO2YnPy2CfujFMFeLQuwO.R4SJg/6gI4w5f7.Ifnr8w4qrK', '2026-01-01 00:00:00+00', '{"full_name":"Suspended Test"}'::jsonb)
ON CONFLICT (id) DO UPDATE SET
  email = EXCLUDED.email,
  encrypted_password = EXCLUDED.encrypted_password,
  email_confirmed_at = EXCLUDED.email_confirmed_at,
  raw_user_meta_data = EXCLUDED.raw_user_meta_data;

UPDATE public.profiles AS profile
SET
  id = fixture.profile_id,
  email = fixture.email,
  full_name = fixture.full_name,
  role = fixture.role,
  linked_person = fixture.linked_person,
  edit_root_person_id = fixture.edit_root_person_id,
  is_verified = fixture.is_verified,
  is_suspended = fixture.is_suspended,
  verified_at = CASE WHEN fixture.is_verified THEN '2026-01-01 00:00:00+00'::timestamptz ELSE NULL END,
  suspended_at = CASE WHEN fixture.is_suspended THEN '2026-01-02 00:00:00+00'::timestamptz ELSE NULL END,
  suspended_reason = CASE WHEN fixture.is_suspended THEN 'Local security fixture' ELSE NULL END,
  created_at = '2026-01-01 00:00:00+00',
  updated_at = '2026-01-01 00:00:00+00'
FROM (
  VALUES
    (
      '20000000-0000-0000-0000-000000000001'::uuid,
      '30000000-0000-0000-0000-000000000001'::uuid,
      'viewer@example.test',
      'Viewer Test',
      'viewer',
      NULL::uuid,
      NULL::uuid,
      true,
      false
    ),
    (
      '20000000-0000-0000-0000-000000000002'::uuid,
      '30000000-0000-0000-0000-000000000002'::uuid,
      'linked-viewer@example.test',
      'Linked Viewer Test',
      'viewer',
      '10000000-0000-0000-0000-000000000004'::uuid,
      NULL::uuid,
      true,
      false
    ),
    (
      '20000000-0000-0000-0000-000000000003'::uuid,
      '30000000-0000-0000-0000-000000000003'::uuid,
      'scoped-editor@example.test',
      'Scoped Editor Test',
      'editor',
      NULL::uuid,
      '10000000-0000-0000-0000-000000000003'::uuid,
      true,
      false
    ),
    (
      '20000000-0000-0000-0000-000000000004'::uuid,
      '30000000-0000-0000-0000-000000000004'::uuid,
      'global-editor@example.test',
      'Global Editor Test',
      'editor',
      NULL::uuid,
      NULL::uuid,
      true,
      false
    ),
    (
      '20000000-0000-0000-0000-000000000005'::uuid,
      '30000000-0000-0000-0000-000000000005'::uuid,
      'admin@example.test',
      'Admin Test',
      'admin',
      NULL::uuid,
      NULL::uuid,
      true,
      false
    ),
    (
      '20000000-0000-0000-0000-000000000006'::uuid,
      '30000000-0000-0000-0000-000000000006'::uuid,
      'unverified@example.test',
      'Unverified Test',
      'viewer',
      NULL::uuid,
      NULL::uuid,
      false,
      false
    ),
    (
      '20000000-0000-0000-0000-000000000007'::uuid,
      '30000000-0000-0000-0000-000000000007'::uuid,
      'suspended@example.test',
      'Suspended Test',
      'viewer',
      NULL::uuid,
      NULL::uuid,
      true,
      true
    )
) AS fixture(
  user_id,
  profile_id,
  email,
  full_name,
  role,
  linked_person,
  edit_root_person_id,
  is_verified,
  is_suspended
)
WHERE profile.user_id = fixture.user_id;

UPDATE public.profiles AS profile
SET verified_by = '30000000-0000-0000-0000-000000000005'
WHERE profile.user_id IN (
  '20000000-0000-0000-0000-000000000001',
  '20000000-0000-0000-0000-000000000002',
  '20000000-0000-0000-0000-000000000003',
  '20000000-0000-0000-0000-000000000004',
  '20000000-0000-0000-0000-000000000005',
  '20000000-0000-0000-0000-000000000006',
  '20000000-0000-0000-0000-000000000007'
)
AND profile.is_verified = true;

INSERT INTO storage.buckets (
  id,
  name,
  public,
  file_size_limit,
  allowed_mime_types
)
VALUES
  (
    'media',
    'media',
    true,
    104857600,
    ARRAY['image/jpeg', 'image/png', 'image/webp', 'image/gif', 'application/pdf']
  ),
  (
    'documents',
    'documents',
    true,
    104857600,
    ARRAY['application/pdf', 'image/jpeg', 'image/png', 'image/webp']
  )
ON CONFLICT (id) DO UPDATE SET
  name = EXCLUDED.name,
  public = EXCLUDED.public,
  file_size_limit = EXCLUDED.file_size_limit,
  allowed_mime_types = EXCLUDED.allowed_mime_types;

COMMIT;
