import { beforeEach, describe, expect, it, vi } from 'vitest';
import { supabase } from './supabase';
import { getRecentActivities } from './supabase-data';

vi.mock('./supabase', () => ({
  supabase: {
    from: vi.fn(),
  },
}));

const PERSON_ID = '11111111-1111-4111-8111-111111111111';

describe('getRecentActivities', () => {
  const selections: Array<{ table: string; columns: string }> = [];
  const personIdFilters: string[][] = [];

  beforeEach(() => {
    selections.length = 0;
    personIdFilters.length = 0;
    vi.mocked(supabase.from).mockReset();

    vi.mocked(supabase.from).mockImplementation(((table: string) => {
      let selectedColumns = '';
      const builder = {
        select(columns: string) {
          selectedColumns = columns;
          selections.push({ table, columns });
          return builder;
        },
        order() {
          return builder;
        },
        limit() {
          const dataByTable: Record<string, Record<string, unknown>[]> = {
            people_visible: [],
            contributions: [{
              id: 'contribution-1',
              target_person: PERSON_ID,
              change_type: 'update',
              changes: { phone: '0123' },
              status: 'pending',
              created_at: '2026-08-10T10:00:00Z',
            }],
            events: [],
            achievements: [{
              id: 'achievement-1',
              person_id: PERSON_ID,
              title: 'Thành tích',
              created_at: '2026-08-10T09:00:00Z',
            }],
            fund_transactions: [],
            clan_articles: [],
          };
          return Promise.resolve({ data: dataByTable[table] ?? [], error: null });
        },
        in(_column: string, ids: string[]) {
          personIdFilters.push(ids);
          const data = selectedColumns === 'id, display_name'
            ? [{ id: PERSON_ID, display_name: 'Đào An' }]
            : [];
          return Promise.resolve({ data, error: null });
        },
      };
      return builder;
    }) as never);
  });

  it('resolves contribution and achievement names through people_visible without base-table embeds', async () => {
    const activities = await getRecentActivities();

    expect(selections.every(({ columns }) => !columns.includes(':people'))).toBe(true);
    expect(personIdFilters).toEqual([[PERSON_ID]]);
    expect(activities.find(({ id }) => id === 'contrib-contribution-1')?.title)
      .toContain('Đào An');
    expect(activities.find(({ id }) => id === 'achievement-achievement-1')?.description)
      .toBe('Dành cho Đào An');
  });
});
