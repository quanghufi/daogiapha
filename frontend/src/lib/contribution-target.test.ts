import { describe, expect, it } from 'vitest';
import { getRequestedContributionTarget } from './contribution-target';

const PERSON_ID = '11111111-1111-4111-8111-111111111111';

describe('getRequestedContributionTarget', () => {
  it('accepts an explicit open request with a valid UUID', () => {
    expect(getRequestedContributionTarget({ person: PERSON_ID, open: '1' })).toBe(PERSON_ID);
  });

  it.each([
    [{ person: PERSON_ID }],
    [{ person: PERSON_ID, open: '0' }],
    [{ person: 'not-a-uuid', open: '1' }],
    [{ person: [PERSON_ID], open: '1' }],
  ])('rejects malformed or non-open query input: %o', (query) => {
    expect(getRequestedContributionTarget(query)).toBeNull();
  });
});
