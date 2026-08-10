import { beforeEach, describe, expect, it, vi } from 'vitest';
import { supabase } from './supabase';
import * as dataModule from './supabase-data';
import type { CreatePersonInput, Person } from '@/types';

vi.mock('./supabase', () => ({
  supabase: {
    rpc: vi.fn(),
  },
}));

type GenealogyDataApi = typeof dataModule & {
  createChildPerson: (
    input: CreatePersonInput,
    fatherId: string | null,
    motherId: string | null,
  ) => Promise<Person>;
  createSpousePerson: (input: CreatePersonInput, anchorPersonId: string) => Promise<Person>;
};

const genealogyData = dataModule as GenealogyDataApi;

const personInput = {
  handle: 'dao-an',
  display_name: 'Đào An',
  gender: 1 as const,
  generation: 4,
  birth_date: '',
  is_living: true,
  is_patrilineal: true,
  privacy_level: 0,
};

const createdPerson = { id: 'created-person' } as Person;

describe('atomic genealogy creation RPCs', () => {
  beforeEach(() => {
    vi.mocked(supabase.rpc).mockReset();
    vi.mocked(supabase.rpc).mockResolvedValue({
      data: createdPerson,
      error: null,
      count: null,
      status: 200,
      statusText: 'OK',
    });
  });

  it('creates and links a child in one create_child_person call', async () => {
    const result = await genealogyData.createChildPerson(personInput, 'father-1', null);

    expect(result).toBe(createdPerson);
    expect(supabase.rpc).toHaveBeenCalledOnce();
    expect(supabase.rpc).toHaveBeenCalledWith('create_child_person', {
      person_data: { ...personInput, birth_date: null },
      father_id: 'father-1',
      mother_id: null,
    });
  });

  it('creates and links a spouse in one create_spouse_person call', async () => {
    const result = await genealogyData.createSpousePerson(personInput, 'anchor-1');

    expect(result).toBe(createdPerson);
    expect(supabase.rpc).toHaveBeenCalledOnce();
    expect(supabase.rpc).toHaveBeenCalledWith('create_spouse_person', {
      person_data: { ...personInput, birth_date: null },
      anchor_person_id: 'anchor-1',
    });
  });
});
