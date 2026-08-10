BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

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

SELECT plan(72);

-- Assert ACLs directly so row-level policies cannot make a leaked base-table
-- grant look safe for application clients.
SELECT ok(NOT has_table_privilege('authenticated', 'public.people', 'SELECT'), 'authenticated has no SELECT grant on people');
SELECT ok(NOT has_table_privilege('authenticated', 'public.people', 'INSERT'), 'authenticated has no INSERT grant on people');
SELECT ok(NOT has_table_privilege('authenticated', 'public.people', 'UPDATE'), 'authenticated has no UPDATE grant on people');
SELECT ok(NOT has_table_privilege('authenticated', 'public.people', 'DELETE'), 'authenticated has no DELETE grant on people');
SELECT ok(NOT has_table_privilege('authenticated', 'public.profiles', 'SELECT'), 'authenticated has no SELECT grant on profiles');
SELECT ok(NOT has_table_privilege('authenticated', 'public.profiles', 'INSERT'), 'authenticated has no INSERT grant on profiles');
SELECT ok(NOT has_table_privilege('authenticated', 'public.profiles', 'UPDATE'), 'authenticated has no UPDATE grant on profiles');
SELECT ok(NOT has_table_privilege('authenticated', 'public.profiles', 'DELETE'), 'authenticated has no DELETE grant on profiles');
SELECT ok(NOT has_table_privilege('authenticated', 'public.families', 'SELECT'), 'authenticated has no SELECT grant on families');
SELECT ok(NOT has_table_privilege('authenticated', 'public.families', 'INSERT'), 'authenticated has no INSERT grant on families');
SELECT ok(NOT has_table_privilege('authenticated', 'public.families', 'UPDATE'), 'authenticated has no UPDATE grant on families');
SELECT ok(NOT has_table_privilege('authenticated', 'public.families', 'DELETE'), 'authenticated has no DELETE grant on families');
SELECT ok(NOT has_table_privilege('authenticated', 'public.children', 'SELECT'), 'authenticated has no SELECT grant on children');
SELECT ok(NOT has_table_privilege('authenticated', 'public.children', 'INSERT'), 'authenticated has no INSERT grant on children');
SELECT ok(NOT has_table_privilege('authenticated', 'public.children', 'UPDATE'), 'authenticated has no UPDATE grant on children');
SELECT ok(NOT has_table_privilege('authenticated', 'public.children', 'DELETE'), 'authenticated has no DELETE grant on children');

SELECT ok(NOT has_table_privilege('anon', 'public.people', 'SELECT'), 'anon has no SELECT grant on people');
SELECT ok(NOT has_table_privilege('anon', 'public.people', 'INSERT'), 'anon has no INSERT grant on people');
SELECT ok(NOT has_table_privilege('anon', 'public.people', 'UPDATE'), 'anon has no UPDATE grant on people');
SELECT ok(NOT has_table_privilege('anon', 'public.people', 'DELETE'), 'anon has no DELETE grant on people');
SELECT ok(NOT has_table_privilege('anon', 'public.profiles', 'SELECT'), 'anon has no SELECT grant on profiles');
SELECT ok(NOT has_table_privilege('anon', 'public.profiles', 'INSERT'), 'anon has no INSERT grant on profiles');
SELECT ok(NOT has_table_privilege('anon', 'public.profiles', 'UPDATE'), 'anon has no UPDATE grant on profiles');
SELECT ok(NOT has_table_privilege('anon', 'public.profiles', 'DELETE'), 'anon has no DELETE grant on profiles');
SELECT ok(NOT has_table_privilege('anon', 'public.families', 'SELECT'), 'anon has no SELECT grant on families');
SELECT ok(NOT has_table_privilege('anon', 'public.families', 'INSERT'), 'anon has no INSERT grant on families');
SELECT ok(NOT has_table_privilege('anon', 'public.families', 'UPDATE'), 'anon has no UPDATE grant on families');
SELECT ok(NOT has_table_privilege('anon', 'public.families', 'DELETE'), 'anon has no DELETE grant on families');
SELECT ok(NOT has_table_privilege('anon', 'public.children', 'SELECT'), 'anon has no SELECT grant on children');
SELECT ok(NOT has_table_privilege('anon', 'public.children', 'INSERT'), 'anon has no INSERT grant on children');
SELECT ok(NOT has_table_privilege('anon', 'public.children', 'UPDATE'), 'anon has no UPDATE grant on children');
SELECT ok(NOT has_table_privilege('anon', 'public.children', 'DELETE'), 'anon has no DELETE grant on children');

-- Reserve valid auth identities for the direct profile INSERT probes. The auth
-- trigger creates profiles, so remove those generated rows before assuming a
-- client role; the surrounding transaction rolls all fixture changes back.
INSERT INTO auth.users (id, email, raw_user_meta_data)
VALUES
  (
    '21000000-0000-0000-0000-000000000101',
    'lockdown-anon@example.test',
    '{"full_name":"Lockdown Anon Insert"}'::jsonb
  ),
  (
    '21000000-0000-0000-0000-000000000201',
    'lockdown-viewer@example.test',
    '{"full_name":"Lockdown Viewer Insert"}'::jsonb
  )
ON CONFLICT (id) DO UPDATE SET
  email = EXCLUDED.email,
  raw_user_meta_data = EXCLUDED.raw_user_meta_data;

DELETE FROM public.profiles
WHERE user_id IN (
  '21000000-0000-0000-0000-000000000101',
  '21000000-0000-0000-0000-000000000201'
);

-- Even privileged application identities must read projections, never tables.
SET LOCAL request.jwt.claim.sub = '20000000-0000-0000-0000-000000000005';
SET LOCAL request.jwt.claim.role = 'authenticated';
SET LOCAL ROLE authenticated;

SELECT ok(pg_temp.security_rejected($sql$SELECT id FROM public.people WHERE id = '10000000-0000-0000-0000-000000000001'$sql$), 'admin cannot directly select people');
SELECT ok(pg_temp.security_rejected($sql$SELECT user_id FROM public.profiles WHERE user_id = '20000000-0000-0000-0000-000000000005'$sql$), 'admin cannot directly select profiles');
SELECT ok(pg_temp.security_rejected($sql$SELECT id FROM public.families WHERE id = '40000000-0000-0000-0000-000000000001'$sql$), 'admin cannot directly select families');
SELECT ok(pg_temp.security_rejected($sql$SELECT id FROM public.children WHERE id = '50000000-0000-0000-0000-000000000001'$sql$), 'admin cannot directly select children');

RESET ROLE;
SET LOCAL request.jwt.claim.sub = '20000000-0000-0000-0000-000000000004';
SET LOCAL ROLE authenticated;

SELECT ok(pg_temp.security_rejected($sql$SELECT id FROM public.people WHERE id = '10000000-0000-0000-0000-000000000001'$sql$), 'global editor cannot directly select people');
SELECT ok(pg_temp.security_rejected($sql$SELECT user_id FROM public.profiles WHERE user_id = '20000000-0000-0000-0000-000000000004'$sql$), 'global editor cannot directly select profiles');
SELECT ok(pg_temp.security_rejected($sql$SELECT id FROM public.families WHERE id = '40000000-0000-0000-0000-000000000001'$sql$), 'global editor cannot directly select families');
SELECT ok(pg_temp.security_rejected($sql$SELECT id FROM public.children WHERE id = '50000000-0000-0000-0000-000000000001'$sql$), 'global editor cannot directly select children');

RESET ROLE;
SET LOCAL request.jwt.claim.sub = '';
SET LOCAL request.jwt.claim.role = 'anon';
SET LOCAL ROLE anon;

SELECT ok(pg_temp.security_rejected($sql$SELECT id FROM public.people WHERE id = '10000000-0000-0000-0000-000000000001'$sql$), 'anonymous client cannot directly select people');
SELECT ok(pg_temp.security_rejected($sql$SELECT user_id FROM public.profiles WHERE user_id = '20000000-0000-0000-0000-000000000006'$sql$), 'anonymous client cannot directly select profiles');
SELECT ok(pg_temp.security_rejected($sql$SELECT id FROM public.families WHERE id = '40000000-0000-0000-0000-000000000001'$sql$), 'anonymous client cannot directly select families');
SELECT ok(pg_temp.security_rejected($sql$SELECT id FROM public.children WHERE id = '50000000-0000-0000-0000-000000000001'$sql$), 'anonymous client cannot directly select children');

SELECT ok(pg_temp.security_rejected($sql$INSERT INTO public.people (id, handle, display_name, gender, generation) VALUES ('11000000-0000-0000-0000-000000000101', 'test-lockdown-anon-person', 'Lockdown Anon Person', 1, 9)$sql$), 'anonymous client cannot directly insert people');
SELECT ok(pg_temp.security_rejected($sql$INSERT INTO public.profiles (id, user_id, email, full_name, role) VALUES ('31000000-0000-0000-0000-000000000101', '21000000-0000-0000-0000-000000000101', 'lockdown-anon@example.test', 'Lockdown Anon Insert', 'viewer')$sql$), 'anonymous client cannot directly insert profiles');
SELECT ok(pg_temp.security_rejected($sql$INSERT INTO public.families (id, handle) VALUES ('41000000-0000-0000-0000-000000000101', 'test-lockdown-anon-family')$sql$), 'anonymous client cannot directly insert families');
SELECT ok(pg_temp.security_rejected($sql$INSERT INTO public.children (id, family_id, person_id, sort_order) VALUES ('51000000-0000-0000-0000-000000000101', '40000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000004', 99)$sql$), 'anonymous client cannot directly insert children');

SELECT ok(pg_temp.security_rejected($sql$UPDATE public.people SET occupation = 'anonymous direct update' WHERE id = '10000000-0000-0000-0000-000000000001'$sql$), 'anonymous client cannot directly update people');
SELECT ok(pg_temp.security_rejected($sql$UPDATE public.profiles SET full_name = 'Anonymous Direct Update' WHERE user_id = '20000000-0000-0000-0000-000000000006'$sql$), 'anonymous client cannot directly update profiles');
SELECT ok(pg_temp.security_rejected($sql$UPDATE public.families SET notes = 'anonymous direct update' WHERE id = '40000000-0000-0000-0000-000000000001'$sql$), 'anonymous client cannot directly update families');
SELECT ok(pg_temp.security_rejected($sql$UPDATE public.children SET sort_order = 99 WHERE id = '50000000-0000-0000-0000-000000000001'$sql$), 'anonymous client cannot directly update children');

SELECT ok(pg_temp.security_rejected($sql$DELETE FROM public.children WHERE id = '50000000-0000-0000-0000-000000000001'$sql$), 'anonymous client cannot directly delete children');
SELECT ok(pg_temp.security_rejected($sql$DELETE FROM public.families WHERE id = '40000000-0000-0000-0000-000000000001'$sql$), 'anonymous client cannot directly delete families');
SELECT ok(pg_temp.security_rejected($sql$DELETE FROM public.people WHERE id = '10000000-0000-0000-0000-000000000001'$sql$), 'anonymous client cannot directly delete people');
SELECT ok(pg_temp.security_rejected($sql$DELETE FROM public.profiles WHERE user_id = '20000000-0000-0000-0000-000000000006'$sql$), 'anonymous client cannot directly delete profiles');

RESET ROLE;
SET LOCAL request.jwt.claim.sub = '20000000-0000-0000-0000-000000000001';
SET LOCAL request.jwt.claim.role = 'authenticated';
SET LOCAL ROLE authenticated;

SELECT ok(pg_temp.security_rejected($sql$SELECT id FROM public.people WHERE id = '10000000-0000-0000-0000-000000000005'$sql$), 'verified viewer cannot directly select people');
SELECT ok(pg_temp.security_rejected($sql$SELECT user_id FROM public.profiles WHERE user_id = '20000000-0000-0000-0000-000000000001'$sql$), 'verified viewer cannot directly select profiles');
SELECT ok(pg_temp.security_rejected($sql$SELECT id FROM public.families WHERE id = '40000000-0000-0000-0000-000000000002'$sql$), 'verified viewer cannot directly select families');
SELECT ok(pg_temp.security_rejected($sql$SELECT id FROM public.children WHERE id = '50000000-0000-0000-0000-000000000002'$sql$), 'verified viewer cannot directly select children');

SELECT ok(pg_temp.security_rejected($sql$INSERT INTO public.people (id, handle, display_name, gender, generation) VALUES ('11000000-0000-0000-0000-000000000201', 'test-lockdown-viewer-person', 'Lockdown Viewer Person', 1, 9)$sql$), 'verified viewer cannot directly insert people');
SELECT ok(pg_temp.security_rejected($sql$INSERT INTO public.profiles (id, user_id, email, full_name, role) VALUES ('31000000-0000-0000-0000-000000000201', '21000000-0000-0000-0000-000000000201', 'lockdown-viewer@example.test', 'Lockdown Viewer Insert', 'viewer')$sql$), 'verified viewer cannot directly insert profiles');
SELECT ok(pg_temp.security_rejected($sql$INSERT INTO public.families (id, handle) VALUES ('41000000-0000-0000-0000-000000000201', 'test-lockdown-viewer-family')$sql$), 'verified viewer cannot directly insert families');
SELECT ok(pg_temp.security_rejected($sql$INSERT INTO public.children (id, family_id, person_id, sort_order) VALUES ('51000000-0000-0000-0000-000000000201', '40000000-0000-0000-0000-000000000002', '10000000-0000-0000-0000-000000000005', 99)$sql$), 'verified viewer cannot directly insert children');

SELECT ok(pg_temp.security_rejected($sql$UPDATE public.people SET occupation = 'viewer direct update' WHERE id = '10000000-0000-0000-0000-000000000005'$sql$), 'verified viewer cannot directly update people');
SELECT ok(pg_temp.security_rejected($sql$UPDATE public.profiles SET full_name = 'Viewer Direct Update' WHERE user_id = '20000000-0000-0000-0000-000000000001'$sql$), 'verified viewer cannot directly update profiles');
SELECT ok(pg_temp.security_rejected($sql$UPDATE public.families SET notes = 'viewer direct update' WHERE id = '40000000-0000-0000-0000-000000000002'$sql$), 'verified viewer cannot directly update families');
SELECT ok(pg_temp.security_rejected($sql$UPDATE public.children SET sort_order = 99 WHERE id = '50000000-0000-0000-0000-000000000002'$sql$), 'verified viewer cannot directly update children');

SELECT ok(pg_temp.security_rejected($sql$DELETE FROM public.children WHERE id = '50000000-0000-0000-0000-000000000002'$sql$), 'verified viewer cannot directly delete children');
SELECT ok(pg_temp.security_rejected($sql$DELETE FROM public.families WHERE id = '40000000-0000-0000-0000-000000000002'$sql$), 'verified viewer cannot directly delete families');
SELECT ok(pg_temp.security_rejected($sql$DELETE FROM public.people WHERE id = '10000000-0000-0000-0000-000000000005'$sql$), 'verified viewer cannot directly delete people');
SELECT ok(pg_temp.security_rejected($sql$DELETE FROM public.profiles WHERE user_id = '20000000-0000-0000-0000-000000000001'$sql$), 'verified viewer cannot directly delete profiles');

SELECT * FROM finish();
ROLLBACK;
