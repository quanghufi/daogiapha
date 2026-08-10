import { describe, expect, it } from 'vitest';
import { canAccessPersonCreationForm } from './person-creation-access';
import type { Profile } from '@/types';

function profile(
  role: Profile['role'],
  overrides: Partial<Pick<Profile, 'is_verified' | 'is_suspended'>> = {},
) {
  return {
    role,
    is_verified: true,
    is_suspended: false,
    ...overrides,
  };
}

describe('canAccessPersonCreationForm', () => {
  it.each([
    [profile('admin'), true],
    [profile('editor'), true],
    [profile('viewer'), false],
    [profile('editor', { is_verified: false }), false],
    [profile('admin', { is_suspended: true }), false],
    [null, false],
  ])('returns %s for %o', (candidate, expected) => {
    expect(canAccessPersonCreationForm(candidate)).toBe(expected);
  });
});
