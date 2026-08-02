BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

CREATE OR REPLACE FUNCTION pg_temp.visible_person_sensitive(target_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
AS $$
DECLARE
  source_relation TEXT;
  snapshot JSONB;
BEGIN
  source_relation := CASE
    WHEN to_regclass('public.people_visible') IS NULL THEN 'public.people'
    ELSE 'public.people_visible'
  END;

  EXECUTE format(
    'SELECT jsonb_build_object('
      || '''phone'', phone, '
      || '''email'', email, '
      || '''zalo'', zalo, '
      || '''facebook'', facebook, '
      || '''address'', address, '
      || '''notes'', notes) '
      || 'FROM %s WHERE id = $1',
    source_relation
  )
  INTO snapshot
  USING target_id;

  RETURN snapshot;
END;
$$;

CREATE OR REPLACE FUNCTION pg_temp.person_is_visible(target_id UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
  source_relation TEXT;
  visible BOOLEAN;
BEGIN
  source_relation := CASE
    WHEN to_regclass('public.people_visible') IS NULL THEN 'public.people'
    ELSE 'public.people_visible'
  END;

  EXECUTE format(
    'SELECT EXISTS (SELECT 1 FROM %s WHERE id = $1)',
    source_relation
  )
  INTO visible
  USING target_id;

  RETURN visible;
END;
$$;

CREATE OR REPLACE FUNCTION pg_temp.security_rejected(command TEXT)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
BEGIN
  EXECUTE command;
  RETURN false;
EXCEPTION
  WHEN OTHERS THEN
    RETURN SQLSTATE IN ('42501', 'P0001');
END;
$$;

SELECT plan(21);

SET LOCAL request.jwt.claim.sub = '';
SET LOCAL request.jwt.claim.role = 'anon';
SET LOCAL ROLE anon;

SELECT ok(
  pg_temp.person_is_visible('10000000-0000-0000-0000-000000000001'),
  'anonymous guest can see a privacy-level-0 person'
);
SELECT ok(
  NOT pg_temp.person_is_visible('10000000-0000-0000-0000-000000000004'),
  'anonymous guest cannot see a privacy-level-2 person'
);

RESET ROLE;
SET LOCAL request.jwt.claim.sub = '20000000-0000-0000-0000-000000000001';
SET LOCAL request.jwt.claim.role = 'authenticated';
SET LOCAL ROLE authenticated;

SELECT ok(
  pg_temp.person_is_visible('10000000-0000-0000-0000-000000000004'),
  'verified viewer can see basic fields for a privacy-level-2 person'
);
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'phone'), NULL::TEXT, 'viewer level-2 phone is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'email'), NULL::TEXT, 'viewer level-2 email is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'zalo'), NULL::TEXT, 'viewer level-2 zalo is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'facebook'), NULL::TEXT, 'viewer level-2 facebook is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'address'), NULL::TEXT, 'viewer level-2 address is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'notes'), NULL::TEXT, 'viewer level-2 notes are masked');

RESET ROLE;
SET LOCAL request.jwt.claim.sub = '20000000-0000-0000-0000-000000000002';
SET LOCAL ROLE authenticated;

SELECT ok(
  pg_temp.person_is_visible('10000000-0000-0000-0000-000000000004'),
  'linked viewer can see their privacy-level-2 person'
);
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'phone'), '0900000004', 'linked viewer sees their phone');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'email'), 'linked-private@example.test', 'linked viewer sees their email');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'zalo'), 'linked-private-zalo', 'linked viewer sees their zalo');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'facebook'), 'https://example.test/linked-private', 'linked viewer sees their facebook');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'address'), '4 Test Lane', 'linked viewer sees their address');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'notes'), 'private linked notes', 'linked viewer sees their notes');
SELECT ok(
  pg_temp.security_rejected($sql$
    UPDATE public.people
    SET notes = 'linked viewer direct edit must be rejected'
    WHERE id = '10000000-0000-0000-0000-000000000004'
  $sql$),
  'linked viewer cannot directly edit their person row'
);

RESET ROLE;
UPDATE public.people
SET notes = 'private linked notes'
WHERE id = '10000000-0000-0000-0000-000000000004';
SET LOCAL request.jwt.claim.sub = '20000000-0000-0000-0000-000000000006';
SET LOCAL ROLE authenticated;

SELECT ok(NOT pg_temp.person_is_visible('10000000-0000-0000-0000-000000000004'), 'unverified user cannot see privacy-level-2 people');
SELECT ok(pg_temp.person_is_visible('10000000-0000-0000-0000-000000000001'), 'unverified user retains guest visibility');

RESET ROLE;
SET LOCAL request.jwt.claim.sub = '20000000-0000-0000-0000-000000000007';
SET LOCAL ROLE authenticated;

SELECT ok(NOT pg_temp.person_is_visible('10000000-0000-0000-0000-000000000004'), 'suspended user cannot see privacy-level-2 people');
SELECT ok(pg_temp.person_is_visible('10000000-0000-0000-0000-000000000001'), 'suspended user retains guest visibility');

SELECT * FROM finish();
ROLLBACK;
