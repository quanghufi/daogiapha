import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { describe, expect, it } from 'vitest';

const migration = readFileSync(
  resolve(process.cwd(), 'supabase/migrations/202608020001_security_expand.sql'),
  'utf8',
);

describe('security expand migration dependency order', () => {
  it('creates privacy projection views before functions that query them', () => {
    const peopleView = migration.indexOf('CREATE OR REPLACE VIEW public.people_visible');
    const capabilitiesFunction = migration.indexOf(
      'CREATE OR REPLACE FUNCTION public.get_person_capabilities',
    );
    const contributionFunction = migration.indexOf(
      'CREATE OR REPLACE FUNCTION public.create_contribution',
    );

    expect(peopleView).toBeGreaterThan(-1);
    expect(capabilitiesFunction).toBeGreaterThan(peopleView);
    expect(contributionFunction).toBeGreaterThan(peopleView);
  });
});
