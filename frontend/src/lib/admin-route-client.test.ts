import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { describe, expect, it } from 'vitest';

const restoreRoute = readFileSync(
  resolve(process.cwd(), 'src/app/api/admin/restore/route.ts'),
  'utf8',
);
const resetRoute = readFileSync(
  resolve(process.cwd(), 'src/app/api/admin/reset/route.ts'),
  'utf8',
);
const mappingPage = readFileSync(
  resolve(process.cwd(), 'src/app/(main)/admin/users/page.tsx'),
  'utf8',
);
const profileData = readFileSync(resolve(process.cwd(), 'src/lib/supabase-data.ts'), 'utf8');

describe('admin RPC actor binding', () => {
  it('uses the cookie-bound session for restore and reset RPCs', () => {
    expect(restoreRoute).toMatch(/restoreBackupObject\(context\.sessionClient/);
    expect(resetRoute).toMatch(/resetAllData\(context\.sessionClient/);
    expect(restoreRoute).not.toMatch(/restoreBackupObject\(context\.serviceClient/);
    expect(resetRoute).not.toMatch(/resetAllData\(context\.serviceClient/);
  });

  it('saves linked person and editor root with one mapping mutation', () => {
    expect(mappingPage).toMatch(/useUpdateUserMapping/);
    expect(mappingPage).toMatch(/updateMapping\.mutateAsync/);
    expect(mappingPage).not.toMatch(/Promise\.all/);
    expect(profileData).toMatch(/export async function updateUserMapping/);
    expect(profileData).not.toMatch(/export async function updateLinkedPerson/);
    expect(profileData).not.toMatch(/export async function updateEditRootPerson/);
  });
});
