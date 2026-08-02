BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

CREATE OR REPLACE FUNCTION pg_temp.visible_person_sensitive(target_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
AS $$
DECLARE
  snapshot JSONB;
BEGIN
  -- Keep projection assertions on the hardened view. A missing view must never
  -- make the test read sensitive columns from the base table.
  IF to_regclass('public.people_visible') IS NULL THEN
    RETURN jsonb_build_object(
      'phone', '__people_visible_missing__',
      'email', '__people_visible_missing__',
      'zalo', '__people_visible_missing__',
      'facebook', '__people_visible_missing__',
      'address', '__people_visible_missing__',
      'notes', '__people_visible_missing__'
    );
  END IF;

  EXECUTE (
    'SELECT jsonb_build_object('
      || '''phone'', phone, '
      || '''email'', email, '
      || '''zalo'', zalo, '
      || '''facebook'', facebook, '
      || '''address'', address, '
      || '''notes'', notes) '
      || 'FROM public.people_visible WHERE id = $1'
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
  visible BOOLEAN;
BEGIN
  IF to_regclass('public.people_visible') IS NULL THEN
    RETURN NULL;
  END IF;

  EXECUTE 'SELECT EXISTS (SELECT 1 FROM public.people_visible WHERE id = $1)'
  INTO visible
  USING target_id;

  RETURN visible;
END;
$$;

CREATE OR REPLACE FUNCTION pg_temp.basic_person_fields_present(target_id UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
  fields_present BOOLEAN;
BEGIN
  IF to_regclass('public.people_visible') IS NULL THEN
    RETURN false;
  END IF;

  EXECUTE (
    'SELECT EXISTS ('
      || 'SELECT 1 FROM public.people_visible '
      || 'WHERE id = $1 '
      || 'AND display_name IS NOT NULL '
      || 'AND gender IS NOT NULL '
      || 'AND generation IS NOT NULL '
      || 'AND chi IS NOT NULL '
      || 'AND birth_year IS NOT NULL '
      || 'AND is_living IS NOT NULL '
      || 'AND hometown IS NOT NULL '
      || 'AND occupation IS NOT NULL '
      || 'AND biography IS NOT NULL'
      || ')'
  )
  INTO fields_present
  USING target_id;

  RETURN fields_present;
END;
$$;

CREATE OR REPLACE FUNCTION pg_temp.security_rejected(command TEXT)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
  caught_sqlstate TEXT;
  caught_message TEXT;
BEGIN
  EXECUTE command;
  RETURN false;
EXCEPTION
  WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS
      caught_sqlstate = RETURNED_SQLSTATE,
      caught_message = MESSAGE_TEXT;

    -- P0001 also covers input validation. Match authorization phrases rather
    -- than loose tokens such as "role", so unrelated validation stays visible.
    RETURN caught_sqlstate = '42501'
      OR (
        caught_sqlstate = 'P0001'
        AND caught_message ~* '(not[[:space:]]+authori[sz]ed|unauthori[sz]ed|authori[sz]ation[[:space:]]+required|authentication[[:space:]]+required|not[[:space:]]+authenticated|permission[[:space:]]+denied|insufficient[[:space:]]+permission|access[[:space:]]+(denied|forbidden)|forbidden|role[[:space:]]+required|requires?[[:space:]].*role|outside[[:space:]].*(scope|subtree)|out[[:space:]]+of[[:space:]]+scope|not[[:space:]]+in[[:space:]].*subtree|active[[:space:]].*member[[:space:]]+required|not[[:space:]]+an?[[:space:]]+active[[:space:]]+member|(account|member|user)[[:space:]]+is[[:space:]]+(unverified|not[[:space:]]+verified|suspended|inactive)|(unverified|suspended|inactive)[[:space:]]+(account|member|user)|(must[[:space:]]+be|is[[:space:]]+not)[[:space:]]+verified|verification[[:space:]]+required)'
      );
END;
$$;

SELECT plan(109);

SET LOCAL request.jwt.claim.sub = '';
SET LOCAL request.jwt.claim.role = 'anon';
SET LOCAL ROLE anon;

SELECT ok(
  pg_temp.security_rejected($sql$
    SELECT phone, email, zalo, facebook, address, notes
    FROM public.people
    WHERE id = '10000000-0000-0000-0000-000000000004'
  $sql$),
  'anonymous guest cannot read sensitive columns from the base people table'
);
SELECT ok(
  pg_temp.person_is_visible('10000000-0000-0000-0000-000000000001'),
  'anonymous guest can see a privacy-level-0 person'
);
SELECT ok(
  pg_temp.basic_person_fields_present('10000000-0000-0000-0000-000000000001'),
  'anonymous guest sees complete basic fields for a privacy-level-0 person'
);
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000001')->>'phone'), NULL::TEXT, 'anonymous level-0 phone is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000001')->>'email'), NULL::TEXT, 'anonymous level-0 email is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000001')->>'zalo'), NULL::TEXT, 'anonymous level-0 zalo is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000001')->>'facebook'), NULL::TEXT, 'anonymous level-0 facebook is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000001')->>'address'), NULL::TEXT, 'anonymous level-0 address is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000001')->>'notes'), NULL::TEXT, 'anonymous level-0 notes are masked');
SELECT ok(
  NOT pg_temp.person_is_visible('10000000-0000-0000-0000-000000000003'),
  'anonymous guest cannot see a privacy-level-1 person'
);
SELECT ok(
  NOT pg_temp.person_is_visible('10000000-0000-0000-0000-000000000004'),
  'anonymous guest cannot see a privacy-level-2 person'
);
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'phone'), NULL::TEXT, 'anonymous level-2 phone is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'email'), NULL::TEXT, 'anonymous level-2 email is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'zalo'), NULL::TEXT, 'anonymous level-2 zalo is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'facebook'), NULL::TEXT, 'anonymous level-2 facebook is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'address'), NULL::TEXT, 'anonymous level-2 address is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'notes'), NULL::TEXT, 'anonymous level-2 notes are masked');

RESET ROLE;
SET LOCAL request.jwt.claim.sub = '20000000-0000-0000-0000-000000000001';
SET LOCAL request.jwt.claim.role = 'authenticated';
SET LOCAL ROLE authenticated;

SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000001')->>'phone'), '0900000001', 'verified viewer sees level-0 phone');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000001')->>'email'), 'public-root@example.test', 'verified viewer sees level-0 email');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000001')->>'zalo'), 'public-root-zalo', 'verified viewer sees level-0 zalo');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000001')->>'facebook'), 'https://example.test/public-root', 'verified viewer sees level-0 facebook');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000001')->>'address'), '1 Test Lane', 'verified viewer sees level-0 address');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000001')->>'notes'), 'public notes', 'verified viewer sees level-0 notes');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000003')->>'phone'), '0900000003', 'verified viewer sees level-1 phone');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000003')->>'email'), 'scoped-root@example.test', 'verified viewer sees level-1 email');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000003')->>'zalo'), 'scoped-root-zalo', 'verified viewer sees level-1 zalo');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000003')->>'facebook'), 'https://example.test/scoped-root', 'verified viewer sees level-1 facebook');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000003')->>'address'), '3 Test Lane', 'verified viewer sees level-1 address');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000003')->>'notes'), 'member notes', 'verified viewer sees level-1 notes');
SELECT ok(
  pg_temp.security_rejected($sql$
    SELECT phone, email, zalo, facebook, address, notes
    FROM public.people
    WHERE id = '10000000-0000-0000-0000-000000000004'
  $sql$),
  'verified viewer cannot read sensitive columns from the base people table'
);
SELECT ok(
  pg_temp.person_is_visible('10000000-0000-0000-0000-000000000004'),
  'verified viewer can see basic fields for a privacy-level-2 person'
);
SELECT ok(
  pg_temp.basic_person_fields_present('10000000-0000-0000-0000-000000000004'),
  'verified viewer sees complete basic fields for a privacy-level-2 person'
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
SELECT ok(
  pg_temp.basic_person_fields_present('10000000-0000-0000-0000-000000000004'),
  'linked viewer sees complete basic fields for their privacy-level-2 person'
);
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'phone'), '0900000004', 'linked viewer sees their phone');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'email'), 'linked-private@example.test', 'linked viewer sees their email');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'zalo'), 'linked-private-zalo', 'linked viewer sees their zalo');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'facebook'), 'https://example.test/linked-private', 'linked viewer sees their facebook');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'address'), '4 Test Lane', 'linked viewer sees their address');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'notes'), 'private linked notes', 'linked viewer sees their notes');
SELECT ok(
  NOT pg_temp.person_is_visible('10000000-0000-0000-0000-000000000005'),
  'linked viewer cannot see another privacy-level-2 person'
);
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000005')->>'phone'), NULL::TEXT, 'linked viewer outside level-2 phone is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000005')->>'email'), NULL::TEXT, 'linked viewer outside level-2 email is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000005')->>'zalo'), NULL::TEXT, 'linked viewer outside level-2 zalo is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000005')->>'facebook'), NULL::TEXT, 'linked viewer outside level-2 facebook is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000005')->>'address'), NULL::TEXT, 'linked viewer outside level-2 address is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000005')->>'notes'), NULL::TEXT, 'linked viewer outside level-2 notes are masked');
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

SET LOCAL request.jwt.claim.sub = '20000000-0000-0000-0000-000000000003';
SET LOCAL ROLE authenticated;

SELECT ok(
  pg_temp.basic_person_fields_present('10000000-0000-0000-0000-000000000005'),
  'scoped editor sees complete basic fields for an outside privacy-level-2 person'
);
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000005')->>'phone'), NULL::TEXT, 'scoped editor outside level-2 phone is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000005')->>'email'), NULL::TEXT, 'scoped editor outside level-2 email is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000005')->>'zalo'), NULL::TEXT, 'scoped editor outside level-2 zalo is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000005')->>'facebook'), NULL::TEXT, 'scoped editor outside level-2 facebook is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000005')->>'address'), NULL::TEXT, 'scoped editor outside level-2 address is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000005')->>'notes'), NULL::TEXT, 'scoped editor outside level-2 notes are masked');

RESET ROLE;
SET LOCAL request.jwt.claim.sub = '20000000-0000-0000-0000-000000000004';
SET LOCAL ROLE authenticated;

SELECT ok(
  pg_temp.basic_person_fields_present('10000000-0000-0000-0000-000000000005'),
  'global editor sees complete basic fields for a privacy-level-2 person'
);
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000005')->>'phone'), '0900000005', 'global editor sees level-2 phone');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000005')->>'email'), 'outside-private@example.test', 'global editor sees level-2 email');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000005')->>'zalo'), 'outside-private-zalo', 'global editor sees level-2 zalo');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000005')->>'facebook'), 'https://example.test/outside-private', 'global editor sees level-2 facebook');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000005')->>'address'), '5 Test Lane', 'global editor sees level-2 address');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000005')->>'notes'), 'outside private notes', 'global editor sees level-2 notes');

RESET ROLE;
SET LOCAL request.jwt.claim.sub = '20000000-0000-0000-0000-000000000005';
SET LOCAL ROLE authenticated;

SELECT ok(
  pg_temp.basic_person_fields_present('10000000-0000-0000-0000-000000000005'),
  'admin sees complete basic fields for a privacy-level-2 person'
);
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000005')->>'phone'), '0900000005', 'admin sees level-2 phone');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000005')->>'email'), 'outside-private@example.test', 'admin sees level-2 email');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000005')->>'zalo'), 'outside-private-zalo', 'admin sees level-2 zalo');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000005')->>'facebook'), 'https://example.test/outside-private', 'admin sees level-2 facebook');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000005')->>'address'), '5 Test Lane', 'admin sees level-2 address');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000005')->>'notes'), 'outside private notes', 'admin sees level-2 notes');

RESET ROLE;
-- As postgres, temporarily self-link both inactive fixtures to person 4. Their
-- inactive status must override the link; the outer transaction rolls this back.
UPDATE public.profiles
SET linked_person = '10000000-0000-0000-0000-000000000004'
WHERE user_id IN (
  '20000000-0000-0000-0000-000000000006',
  '20000000-0000-0000-0000-000000000007'
);

SET LOCAL request.jwt.claim.sub = '20000000-0000-0000-0000-000000000006';
SET LOCAL ROLE authenticated;

SELECT ok(
  pg_temp.security_rejected($sql$
    SELECT phone, email, zalo, facebook, address, notes
    FROM public.people
    WHERE id = '10000000-0000-0000-0000-000000000004'
  $sql$),
  'unverified user cannot read sensitive columns from the base people table'
);
SELECT ok(NOT pg_temp.person_is_visible('10000000-0000-0000-0000-000000000003'), 'unverified user cannot see privacy-level-1 people');
SELECT ok(NOT pg_temp.person_is_visible('10000000-0000-0000-0000-000000000004'), 'unverified user cannot see privacy-level-2 people');
SELECT ok(pg_temp.person_is_visible('10000000-0000-0000-0000-000000000001'), 'unverified user retains guest visibility');
SELECT ok(pg_temp.basic_person_fields_present('10000000-0000-0000-0000-000000000001'), 'unverified user sees complete guest-level basic fields');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000001')->>'phone'), NULL::TEXT, 'unverified level-0 phone is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000001')->>'email'), NULL::TEXT, 'unverified level-0 email is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000001')->>'zalo'), NULL::TEXT, 'unverified level-0 zalo is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000001')->>'facebook'), NULL::TEXT, 'unverified level-0 facebook is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000001')->>'address'), NULL::TEXT, 'unverified level-0 address is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000001')->>'notes'), NULL::TEXT, 'unverified level-0 notes are masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'phone'), NULL::TEXT, 'unverified level-2 phone is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'email'), NULL::TEXT, 'unverified level-2 email is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'zalo'), NULL::TEXT, 'unverified level-2 zalo is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'facebook'), NULL::TEXT, 'unverified level-2 facebook is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'address'), NULL::TEXT, 'unverified level-2 address is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'notes'), NULL::TEXT, 'unverified level-2 notes are masked');

RESET ROLE;
SET LOCAL request.jwt.claim.sub = '20000000-0000-0000-0000-000000000007';
SET LOCAL ROLE authenticated;

SELECT ok(
  pg_temp.security_rejected($sql$
    SELECT phone, email, zalo, facebook, address, notes
    FROM public.people
    WHERE id = '10000000-0000-0000-0000-000000000004'
  $sql$),
  'suspended user cannot read sensitive columns from the base people table'
);
SELECT ok(NOT pg_temp.person_is_visible('10000000-0000-0000-0000-000000000003'), 'suspended user cannot see privacy-level-1 people');
SELECT ok(NOT pg_temp.person_is_visible('10000000-0000-0000-0000-000000000004'), 'suspended user cannot see privacy-level-2 people');
SELECT ok(pg_temp.person_is_visible('10000000-0000-0000-0000-000000000001'), 'suspended user retains guest visibility');
SELECT ok(pg_temp.basic_person_fields_present('10000000-0000-0000-0000-000000000001'), 'suspended user sees complete guest-level basic fields');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000001')->>'phone'), NULL::TEXT, 'suspended level-0 phone is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000001')->>'email'), NULL::TEXT, 'suspended level-0 email is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000001')->>'zalo'), NULL::TEXT, 'suspended level-0 zalo is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000001')->>'facebook'), NULL::TEXT, 'suspended level-0 facebook is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000001')->>'address'), NULL::TEXT, 'suspended level-0 address is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000001')->>'notes'), NULL::TEXT, 'suspended level-0 notes are masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'phone'), NULL::TEXT, 'suspended level-2 phone is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'email'), NULL::TEXT, 'suspended level-2 email is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'zalo'), NULL::TEXT, 'suspended level-2 zalo is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'facebook'), NULL::TEXT, 'suspended level-2 facebook is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'address'), NULL::TEXT, 'suspended level-2 address is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'notes'), NULL::TEXT, 'suspended level-2 notes are masked');

SELECT * FROM finish();
ROLLBACK;
