import { supabase } from './supabase';
import type {
  Person, Family, Profile, Contribution, Event, Media,
  CreatePersonInput, UpdatePersonInput, CreateMediaInput, ContributionStatus, EventType,
  PersonRelations, TreePerson, TreeFamily, SearchPerson,
  RecentActivity, PeoplePage, UpdateOwnProfileInput, PersonCapabilities,
} from '@/types';
import { STORAGE_BUCKET } from '@/lib/constants';
import { getStorageObjectPath, resolveStorageUrls } from '@/lib/supabase-storage';

export interface PeoplePageFilters {
  search?: string;
  generation?: number;
  chi?: number;
  gender?: 1 | 2;
  isLiving?: boolean;
}

// ═══════════════════════════════════════════════════════════════════════════
// People CRUD
// ═══════════════════════════════════════════════════════════════════════════

function sanitizeCreatePersonInput(input: CreatePersonInput): CreatePersonInput {
  return Object.fromEntries(
    Object.entries(input).map(([key, value]) => [key, value === '' ? null : value]),
  ) as CreatePersonInput;
}

async function resolveProfileAvatar(profile: Profile | null): Promise<Profile | null> {
  if (!profile) return null;
  const raw = profile.avatar_path ?? profile.avatar_url ?? null;
  const path = getStorageObjectPath(raw, STORAGE_BUCKET);
  const urls = await resolveStorageUrls([{
    key: profile.id,
    bucket: STORAGE_BUCKET,
    path,
    fallbackUrl: path ? null : profile.avatar_url ?? null,
  }]);
  return { ...profile, avatar_url: urls[profile.id] ?? profile.avatar_url ?? null };
}

async function resolveProfileAvatars(profiles: Profile[]): Promise<Profile[]> {
  if (profiles.length === 0) return profiles;
  const references = profiles.map((profile) => {
    const raw = profile.avatar_path ?? profile.avatar_url ?? null;
    const path = getStorageObjectPath(raw, STORAGE_BUCKET);
    return {
      key: profile.id,
      bucket: STORAGE_BUCKET,
      path,
      fallbackUrl: path ? null : profile.avatar_url ?? null,
    };
  });
  const urls = await resolveStorageUrls(references);
  return profiles.map((profile) => ({
    ...profile,
    avatar_url: urls[profile.id] ?? profile.avatar_url ?? null,
  }));
}

export async function getPeople(): Promise<Person[]> {
  const { data, error } = await supabase
    .from('people_visible')
    .select(PEOPLE_LIST_COLUMNS)
    .order('generation', { ascending: true })
    .order('display_name', { ascending: true });
  
  if (error) throw error;
  return data || [];
}

export async function getPerson(id: string): Promise<Person | null> {
  const { data, error } = await supabase
    .from('people_visible')
    .select('*')
    .eq('id', id)
    .single();
  
  if (error) {
    if (error.code === 'PGRST116') return null;
    throw error;
  }
  return data;
}

export async function createPerson(input: CreatePersonInput): Promise<Person> {
  // Convert empty strings to null so PostgreSQL typed columns (DATE, URL) don't reject them
  const sanitized = sanitizeCreatePersonInput(input);

  const { data, error } = await supabase.rpc('create_root_person', {
    person_data: sanitized,
  });

  if (error) throw error;
  return data;
}

export async function createChildPerson(
  input: CreatePersonInput,
  fatherId: string | null,
  motherId: string | null,
): Promise<Person> {
  const { data, error } = await supabase.rpc('create_child_person', {
    person_data: sanitizeCreatePersonInput(input),
    father_id: fatherId,
    mother_id: motherId,
  });

  if (error) throw error;
  return data;
}

export async function createSpousePerson(
  input: CreatePersonInput,
  anchorPersonId: string,
): Promise<Person> {
  const { data, error } = await supabase.rpc('create_spouse_person', {
    person_data: sanitizeCreatePersonInput(input),
    anchor_person_id: anchorPersonId,
  });

  if (error) throw error;
  return data;
}

export async function updatePerson(id: string, input: UpdatePersonInput): Promise<Person> {
  // Convert empty strings to null so PostgreSQL typed columns (DATE, URL) don't reject them
  const sanitized = Object.fromEntries(
    Object.entries(input).map(([k, v]) => [k, v === '' ? null : v])
  ) as UpdatePersonInput;

  const { data, error } = await supabase.rpc('update_person_secure', {
    person_id: id,
    patch: sanitized,
  });

  if (error) throw error;
  return data;
}

export async function deletePerson(id: string): Promise<void> {
  const { error } = await supabase.rpc('admin_delete_person', { person_id: id });
  
  if (error) throw error;
}

export async function searchPeople(query: string): Promise<SearchPerson[]> {
  // Escape LIKE special characters to prevent pattern injection
  const escaped = query.replace(/[%_\\]/g, '\\$&');
  const { data, error } = await supabase
    .from('people_visible')
    .select(SEARCH_PERSON_COLUMNS)
    .ilike('display_name', `%${escaped}%`)
    .order('display_name', { ascending: true })
    .limit(20);

  if (error) throw error;
  return data || [];
}

export async function getPeopleByGeneration(generation: number): Promise<Person[]> {
  const { data, error } = await supabase
    .from('people_visible')
    .select(PEOPLE_LIST_COLUMNS)
    .eq('generation', generation)
    .order('display_name', { ascending: true });
  
  if (error) throw error;
  return data || [];
}

/** Cursor pagination over the privacy projection.  The cursor is the last
 * stable UUID in the result set, so the database performs the boundary filter. */
export async function getPeoplePage(
  cursor: string | null = null,
  limit = 100,
  filters: PeoplePageFilters = {},
): Promise<PeoplePage> {
  const safeLimit = Math.min(Math.max(limit, 1), 100);
  let query = supabase
    .from('people_visible')
    .select(PEOPLE_DIRECTORY_COLUMNS)
    .order('id', { ascending: true })
    .limit(safeLimit + 1);
  if (cursor) query = query.gt('id', cursor);
  if (filters.search?.trim()) {
    const escaped = filters.search.trim().replace(/[\\%_,]/g, '\\$&');
    const pattern = `%${escaped}%`;
    query = query.or(
      `display_name.ilike.${pattern},phone.ilike.${pattern},email.ilike.${pattern},address.ilike.${pattern}`,
    );
  }
  if (filters.generation !== undefined) query = query.eq('generation', filters.generation);
  if (filters.chi !== undefined) query = query.eq('chi', filters.chi);
  if (filters.gender !== undefined) query = query.eq('gender', filters.gender);
  if (filters.isLiving !== undefined) query = query.eq('is_living', filters.isLiving);
  const { data, error } = await query;
  if (error) throw error;
  const rows = (data || []) as Person[];
  const hasNext = rows.length > safeLimit;
  const items = hasNext ? rows.slice(0, safeLimit) : rows;
  return { items, nextCursor: hasNext ? items[items.length - 1]?.id ?? null : null };
}

/**
 * Cascade generation update to all descendants when a person's generation changes.
 * BFS through families/children to find all descendants, then batch update.
 */
export async function cascadeGenerationUpdate(personId: string, delta: number): Promise<number> {
  if (delta === 0) return 0;
  const { data, error } = await supabase.rpc('cascade_generation_secure', {
    person_id: personId,
    delta,
  });
  if (error) throw error;
  return Number(data ?? 0);
}

// ═══════════════════════════════════════════════════════════════════════════
// Families CRUD
// ═══════════════════════════════════════════════════════════════════════════

export async function getFamilies(): Promise<Family[]> {
  const { data, error } = await supabase
    .from('families_visible')
    .select(FAMILY_LIST_COLUMNS)
    .order('sort_order', { ascending: true });
  
  if (error) throw error;
  return data || [];
}

export async function getFamily(id: string): Promise<Family | null> {
  const { data, error } = await supabase
    .from('families_visible')
    .select(FAMILY_LIST_COLUMNS)
    .eq('id', id)
    .single();
  
  if (error) {
    if (error.code === 'PGRST116') return null;
    throw error;
  }
  return data;
}

export async function getFamilyChildren(familyId: string): Promise<Person[]> {
  const { data, error } = await supabase
    .from('children_visible')
    .select('person_id, sort_order')
    .eq('family_id', familyId)
    .order('sort_order', { ascending: true });
  
  if (error) throw error;
  if (!data || data.length === 0) return [];
  
  const personIds = data.map(c => c.person_id);
  const { data: people, error: peopleError } = await supabase
    .from('people_visible')
    .select(PEOPLE_LIST_COLUMNS)
    .in('id', personIds);
  
  if (peopleError) throw peopleError;
  
  // Sort by original order
  const orderMap = new Map(data.map(c => [c.person_id, c.sort_order]));
  return (people || []).sort((a, b) => 
    (orderMap.get(a.id) || 0) - (orderMap.get(b.id) || 0)
  );
}

export async function createFamily(input: Omit<Family, 'id' | 'created_at' | 'updated_at'>): Promise<Family> {
  const { data, error } = await supabase.rpc('create_family_secure', {
    family_data: input,
  });
  
  if (error) throw error;
  return data;
}

export async function addChildToFamily(familyId: string, personId: string, sortOrder: number): Promise<void> {
  const { error } = await supabase.rpc('link_existing_child', {
    family_id: familyId,
    child_id: personId,
    sort_order: sortOrder,
  });
  
  if (error) throw error;
}

export async function removeChildFromFamily(familyId: string, personId: string): Promise<void> {
  const { error } = await supabase.rpc('unlink_child_secure', {
    family_id: familyId,
    child_id: personId,
  });

  if (error) throw error;
}

// ─── Person Relations ─────────────────────────────────────────────────────────

export async function getPersonRelations(personId: string): Promise<PersonRelations> {
  // Parallel: find parent family + own families
  const [childRowsRes, ownFamiliesRes] = await Promise.all([
    supabase.from('children_visible').select('family_id').eq('person_id', personId),
    supabase
      .from('families_visible')
      .select(FAMILY_LIST_COLUMNS)
      .or(`father_id.eq.${personId},mother_id.eq.${personId}`)
      .order('sort_order', { ascending: true }),
  ]);

  if (childRowsRes.error) throw childRowsRes.error;
  if (ownFamiliesRes.error) throw ownFamiliesRes.error;

  const parentFamilyId = childRowsRes.data?.[0]?.family_id ?? null;
  const ownFamilies: Family[] = ownFamiliesRes.data || [];

  // Parallel: fetch parent family record + sibling rows + own children rows
  const [parentFamilyRes, siblingRowsRes, ownChildrenRowsRes] = await Promise.all([
    parentFamilyId
      ? supabase.from('families_visible').select(FAMILY_LIST_COLUMNS).eq('id', parentFamilyId).single()
      : Promise.resolve({ data: null, error: null }),
    parentFamilyId
      ? supabase
          .from('children_visible')
          .select('person_id, sort_order')
          .eq('family_id', parentFamilyId)
          .order('sort_order', { ascending: true })
      : Promise.resolve({ data: [], error: null }),
    ownFamilies.length > 0
      ? supabase
          .from('children_visible')
          .select('family_id, person_id, sort_order')
          .in('family_id', ownFamilies.map((f) => f.id))
          .order('sort_order', { ascending: true })
      : Promise.resolve({ data: [], error: null }),
  ]);

  if (parentFamilyRes.error && (parentFamilyRes.error as { code?: string }).code !== 'PGRST116')
    throw parentFamilyRes.error;
  if (siblingRowsRes.error) throw siblingRowsRes.error;
  if (ownChildrenRowsRes.error) throw ownChildrenRowsRes.error;

  const parentFamily = parentFamilyRes.data as Family | null;
  const siblingRows = (siblingRowsRes.data || []) as { person_id: string; sort_order: number }[];
  const ownChildrenRows = (ownChildrenRowsRes.data || []) as {
    family_id: string;
    person_id: string;
    sort_order: number;
  }[];

  // Collect all person IDs to batch-fetch
  const personIds = new Set<string>();
  if (parentFamily?.father_id) personIds.add(parentFamily.father_id);
  if (parentFamily?.mother_id) personIds.add(parentFamily.mother_id);
  for (const r of siblingRows) {
    if (r.person_id !== personId) personIds.add(r.person_id);
  }
  for (const f of ownFamilies) {
    if (f.father_id && f.father_id !== personId) personIds.add(f.father_id);
    if (f.mother_id && f.mother_id !== personId) personIds.add(f.mother_id);
  }
  for (const r of ownChildrenRows) personIds.add(r.person_id);

  // Batch fetch persons
  const personMap = new Map<string, Person>();
  if (personIds.size > 0) {
    const { data: persons, error: personsError } = await supabase
      .from('people_visible')
      .select(PEOPLE_LIST_COLUMNS)
      .in('id', [...personIds]);
    if (personsError) throw personsError;
    for (const p of persons || []) personMap.set(p.id, p);
  }

  // Build parentFamily result
  let parentFamilyResult: PersonRelations['parentFamily'] = null;
  if (parentFamily) {
    const siblings = siblingRows
      .filter((r) => r.person_id !== personId)
      .map((r) => personMap.get(r.person_id))
      .filter(Boolean) as Person[];
    parentFamilyResult = {
      family: parentFamily,
      father: parentFamily.father_id ? (personMap.get(parentFamily.father_id) || null) : null,
      mother: parentFamily.mother_id ? (personMap.get(parentFamily.mother_id) || null) : null,
      siblings,
    };
  }

  // Build ownFamilies result
  const childrenByFamily = new Map<string, typeof ownChildrenRows>();
  for (const r of ownChildrenRows) {
    if (!childrenByFamily.has(r.family_id)) childrenByFamily.set(r.family_id, []);
    childrenByFamily.get(r.family_id)!.push(r);
  }

  const resolvedOwnFamilies = ownFamilies.map((family) => {
    const spouseId = family.father_id === personId ? family.mother_id : family.father_id;
    const familyChildren = (childrenByFamily.get(family.id) || [])
      .map((r) => personMap.get(r.person_id))
      .filter(Boolean) as Person[];
    return {
      family,
      spouse: spouseId ? (personMap.get(spouseId) || null) : null,
      children: familyChildren,
    };
  }).filter((entry) => entry.spouse !== null || entry.children.length > 0);

  return { parentFamily: parentFamilyResult, ownFamilies: resolvedOwnFamilies };
}

// Find or create a family for the given parents, then add childPersonId as a child.
export async function addPersonToParentFamily(
  fatherId: string | null,
  motherId: string | null,
  childPersonId: string
): Promise<void> {
  if (!fatherId && !motherId) return;

  // Find existing family matching these parents exactly
  let query = supabase.from('families_visible').select('id');
  if (fatherId) query = query.eq('father_id', fatherId);
  else query = query.is('father_id', null);
  if (motherId) query = query.eq('mother_id', motherId);
  else query = query.is('mother_id', null);

  const { data: existing } = await query.maybeSingle();
  let familyId: string;

  if (existing?.id) {
    familyId = existing.id;
  } else {
    const handle = `fam-${Date.now()}-${Math.random().toString(36).slice(2, 6)}`;
    const insertData: Record<string, unknown> = { handle, sort_order: 0 };
    if (fatherId) insertData.father_id = fatherId;
    if (motherId) insertData.mother_id = motherId;
    const { data: newFamily, error } = await supabase.rpc('create_family_secure', {
      family_data: insertData,
    });
    if (error) throw error;
    familyId = (newFamily as Family).id;
  }

  // Next sort_order
  const { data: existingChildren } = await supabase
    .from('children_visible')
    .select('sort_order')
    .eq('family_id', familyId)
    .order('sort_order', { ascending: false })
    .limit(1);
  const nextSortOrder = existingChildren?.length ? existingChildren[0].sort_order + 1 : 0;

  await addChildToFamily(familyId, childPersonId, nextSortOrder);
}

// Create a new family linking personId (as father if gender=1, mother if gender=2) with spouseId.
export async function createSpouseFamily(
  personId: string,
  personGender: 1 | 2,
  spouseId: string
): Promise<Family> {
  const fatherId = personGender === 1 ? personId : spouseId;
  const motherId = personGender === 2 ? personId : spouseId;

  // Return existing family if one already links these two people (prevents duplicates on double-submit)
  const { data: existing } = await supabase
    .from('families_visible')
    .select(FAMILY_LIST_COLUMNS)
    .eq('father_id', fatherId)
    .eq('mother_id', motherId)
    .maybeSingle();
  if (existing) return existing as Family;

  const { data, error } = await supabase.rpc('link_existing_spouse', {
    anchor_id: personId,
    spouse_id: spouseId,
  });
  if (error) throw error;
  return data;
}

// Create a family with only one parent (single-parent family, no spouse required).
export async function createSingleParentFamily(
  personId: string,
  personGender: 1 | 2
): Promise<Family> {
  const fatherId = personGender === 1 ? personId : null;
  const motherId = personGender === 2 ? personId : null;

  // Check if a single-parent family already exists for this person
  let query = supabase.from('families_visible').select(FAMILY_LIST_COLUMNS);
  if (fatherId) {
    query = query.eq('father_id', fatherId).is('mother_id', null);
  } else {
    query = query.is('father_id', null).eq('mother_id', motherId!);
  }
  const { data: existing } = await query.maybeSingle();
  if (existing) return existing as Family;

  const handle = `fam-${Date.now()}-${Math.random().toString(36).slice(2, 6)}`;
  const insertData: Record<string, unknown> = { handle, sort_order: 0 };
  if (fatherId) insertData.father_id = fatherId;
  if (motherId) insertData.mother_id = motherId;

  const { data, error } = await supabase.rpc('create_family_secure', {
    family_data: insertData,
  });
  if (error) throw error;
  return data;
}

// ═══════════════════════════════════════════════════════════════════════════
// Profiles (Users)
// ═══════════════════════════════════════════════════════════════════════════

export async function getProfile(): Promise<Profile | null> {
  const { data, error } = await supabase.rpc('get_my_profile');
  if (error) throw error;
  return resolveProfileAvatar((data?.[0] as Profile | undefined) ?? null);
}

export async function getProfiles(): Promise<Profile[]> {
  const { data, error } = await supabase.rpc('admin_list_profiles');
  if (error) throw error;
  return resolveProfileAvatars((data || []) as Profile[]);
}

export async function updateOwnProfile(input: UpdateOwnProfileInput): Promise<Profile> {
  const current = await getProfile();
  const { data, error } = await supabase.rpc('update_own_profile', {
    full_name: input.full_name ?? current?.full_name ?? null,
    avatar_url: Object.prototype.hasOwnProperty.call(input, 'avatar_url')
      ? input.avatar_url ?? null
      : current?.avatar_url ?? null,
    avatar_path: Object.prototype.hasOwnProperty.call(input, 'avatar_path')
      ? input.avatar_path ?? null
      : current?.avatar_path ?? null,
  });
  if (error) throw error;
  return (await resolveProfileAvatar(data as Profile)) as Profile;
}

export async function updateUserRole(userId: string, role: Profile['role']): Promise<Profile> {
  const { data, error } = await supabase.rpc('admin_update_user_role', { user_id: userId, role });
  if (error) throw error;
  return data;
}

// FR-507/508: update both mapping fields in one server-side mutation. Keeping
// the pair together is important: two read-then-write calls can race and
// accidentally clear an editor's boundary while changing the linked person.
export async function updateUserMapping(
  userId: string,
  linkedPersonId: string | null,
  editRootPersonId: string | null,
): Promise<Profile> {
  const { data, error } = await supabase.rpc('admin_set_user_mapping', {
    user_id: userId,
    linked_person_id: linkedPersonId,
    edit_root_id: editRootPersonId,
  });
  if (error) throw error;
  return data;
}

// ─── User Verification & Suspension (Sprint 8) ──────────────────────────────

export async function verifyUser(profileId: string, verifiedByProfileId: string): Promise<Profile> {
  void verifiedByProfileId;
  const target = await getAdminProfileById(profileId);
  const { data, error } = await supabase.rpc('admin_set_user_status', {
    user_id: target.user_id, verified: true, suspended: target.is_suspended, reason: target.suspended_reason ?? null,
  });
  if (error) throw error;
  return data;
}

export async function suspendUser(profileId: string, reason: string): Promise<Profile> {
  const target = await getAdminProfileById(profileId);
  const { data, error } = await supabase.rpc('admin_set_user_status', {
    user_id: target.user_id, verified: target.is_verified, suspended: true, reason,
  });
  if (error) throw error;
  return data;
}

export async function unsuspendUser(profileId: string): Promise<Profile> {
  const target = await getAdminProfileById(profileId);
  const { data, error } = await supabase.rpc('admin_set_user_status', {
    user_id: target.user_id, verified: target.is_verified, suspended: false, reason: null,
  });
  if (error) throw error;
  return data;
}

export async function deleteUserAccount(userId: string): Promise<void> {
  const { error } = await supabase.rpc('admin_delete_user', {
    target_user_id: userId,
  });
  if (error) throw error;
}

export async function getUnverifiedUsers(): Promise<Profile[]> {
  return (await getProfiles()).filter((profile) => !profile.is_verified);
}

export async function getSuspendedUsers(): Promise<Profile[]> {
  return (await getProfiles()).filter((profile) => profile.is_suspended);
}

async function getAdminProfileById(profileId: string): Promise<Profile> {
  const { data, error } = await supabase
    .from('profiles_visible').select('*').eq('id', profileId).single();
  if (error) throw error;
  return data as Profile;
}

// FR-510: check if target person is in the subtree rooted at rootPersonId
// Calls the PostgreSQL function is_person_in_subtree via supabase.rpc
export async function checkPersonInSubtree(
  rootPersonId: string,
  targetPersonId: string,
): Promise<boolean> {
  const { data, error } = await supabase.rpc('is_person_in_subtree', {
    root_id: rootPersonId,
    target_id: targetPersonId,
  });

  if (error) {
    console.error('[RPC] is_person_in_subtree failed — defaulting to false');
    return false;
  }
  return data as boolean;
}

export async function getPersonCapabilities(personId: string): Promise<PersonCapabilities> {
  const { data, error } = await supabase.rpc('get_person_capabilities', { person_id: personId });
  if (error) throw error;
  const row = Array.isArray(data) ? data[0] : data;
  return {
    canViewSensitive: Boolean(row?.can_view_sensitive),
    canSuggest: Boolean(row?.can_suggest),
    canEdit: Boolean(row?.can_edit),
    canDelete: Boolean(row?.can_delete),
  };
}

// ═══════════════════════════════════════════════════════════════════════════
// Statistics
// ═══════════════════════════════════════════════════════════════════════════

export async function getStats(): Promise<{
  totalPeople: number;
  totalGenerations: number;
  totalChi: number;
  livingCount: number;
  deceasedCount: number;
}> {
  const { data: people, error } = await supabase
    .from('people_visible')
    .select('id, generation, chi, is_living');
  
  if (error) throw error;
  
  const generations = new Set(people?.map(p => p.generation) || []);
  const chis = new Set(people?.filter(p => p.chi).map(p => p.chi) || []);
  const living = people?.filter(p => p.is_living).length || 0;
  const deceased = people?.filter(p => !p.is_living).length || 0;
  
  return {
    totalPeople: people?.length || 0,
    totalGenerations: generations.size,
    totalChi: chis.size,
    livingCount: living,
    deceasedCount: deceased,
  };
}

// ═══════════════════════════════════════════════════════════════════════════
// Family Tree Data
// ═══════════════════════════════════════════════════════════════════════════

export interface TreeData {
  people: TreePerson[];
  families: TreeFamily[];
  children: { family_id: string; person_id: string; sort_order: number }[];
}

export interface FullTreeData {
  people: Person[];
  families: Family[];
  children: { family_id: string; person_id: string; sort_order: number }[];
}

const TREE_PERSON_COLUMNS = 'id, display_name, gender, generation, is_living, is_patrilineal, chi, avatar_url, avatar_path, birth_year, death_year';
const TREE_FAMILY_COLUMNS = 'id, father_id, mother_id, sort_order';
const SEARCH_PERSON_COLUMNS = 'id, display_name, gender, generation, birth_year, avatar_url, is_living';
const PEOPLE_LIST_COLUMNS = 'id, handle, display_name, first_name, middle_name, surname, pen_name, taboo_name, gender, generation, chi, birth_date, birth_year, birth_place, death_date, death_year, death_place, death_lunar, is_living, is_patrilineal, hometown, occupation, biography, avatar_url, avatar_path, privacy_level, created_at, updated_at';
const PEOPLE_DIRECTORY_COLUMNS = `${PEOPLE_LIST_COLUMNS}, phone, email, zalo, facebook, address, notes`;
const FAMILY_LIST_COLUMNS = 'id, handle, father_id, mother_id, marriage_date, marriage_place, divorce_date, sort_order, created_at, updated_at';
// GEDCOM export needs life-history and name fields, but must not bulk-load
// contact fields or private notes for every visible person.
const GEDCOM_PERSON_COLUMNS = 'id, handle, display_name, first_name, middle_name, surname, gender, generation, birth_date, birth_year, birth_place, death_date, death_year, death_place, is_living, is_patrilineal, occupation, biography, privacy_level, created_at, updated_at';
const GEDCOM_FAMILY_COLUMNS = 'id, handle, father_id, mother_id, marriage_date, marriage_place, divorce_date, sort_order, created_at, updated_at';

export async function getTreeData(): Promise<TreeData> {
  const [peopleRes, familiesRes, childrenRes] = await Promise.all([
    supabase.from('people_visible').select(TREE_PERSON_COLUMNS),
    supabase.from('families_visible').select(TREE_FAMILY_COLUMNS),
    supabase.from('children_visible').select('family_id, person_id, sort_order'),
  ]);

  if (peopleRes.error) throw peopleRes.error;
  if (familiesRes.error) throw familiesRes.error;
  if (childrenRes.error) throw childrenRes.error;

  return {
    people: peopleRes.data || [],
    families: familiesRes.data || [],
    children: childrenRes.data || [],
  };
}

export async function getFullTreeData(): Promise<FullTreeData> {
  const [peopleRes, familiesRes, childrenRes] = await Promise.all([
    supabase.from('people_visible').select(GEDCOM_PERSON_COLUMNS),
    supabase.from('families_visible').select(GEDCOM_FAMILY_COLUMNS),
    supabase.from('children_visible').select('family_id, person_id, sort_order'),
  ]);

  if (peopleRes.error) throw peopleRes.error;
  if (familiesRes.error) throw familiesRes.error;
  if (childrenRes.error) throw childrenRes.error;

  return {
    people: peopleRes.data || [],
    families: familiesRes.data || [],
    children: childrenRes.data || [],
  };
}

// ═══════════════════════════════════════════════════════════════════════════
// Events (Memorial Calendar)
// ═══════════════════════════════════════════════════════════════════════════

export async function getEvents(): Promise<Event[]> {
  const { data, error } = await supabase
    .from('events')
    .select('*')
    .order('event_date', { ascending: true });

  if (error) throw error;
  return data || [];
}

export async function getEvent(id: string): Promise<Event | null> {
  const { data, error } = await supabase
    .from('events')
    .select('*')
    .eq('id', id)
    .single();

  if (error) {
    if (error.code === 'PGRST116') return null;
    throw error;
  }
  return data;
}

export async function getEventsByType(eventType: EventType): Promise<Event[]> {
  const { data, error } = await supabase
    .from('events')
    .select('*')
    .eq('event_type', eventType)
    .order('event_date', { ascending: true });

  if (error) throw error;
  return data || [];
}

export async function createEvent(input: Omit<Event, 'id' | 'created_at'>): Promise<Event> {
  const { data, error } = await supabase
    .from('events')
    .insert(input)
    .select()
    .single();

  if (error) throw error;
  return data;
}

export async function updateEvent(id: string, input: Partial<Omit<Event, 'id' | 'created_at'>>): Promise<Event> {
  const { data, error } = await supabase
    .from('events')
    .update(input)
    .eq('id', id)
    .select()
    .single();

  if (error) throw error;
  return data;
}

export async function deleteEvent(id: string): Promise<void> {
  const { error } = await supabase
    .from('events')
    .delete()
    .eq('id', id);

  if (error) throw error;
}

// ═══════════════════════════════════════════════════════════════════════════
// Contributions (Edit Suggestions)
// ═══════════════════════════════════════════════════════════════════════════

export async function getContributions(status?: ContributionStatus): Promise<Contribution[]> {
  let query = supabase
    .from('contributions')
    .select('*')
    .order('created_at', { ascending: false });

  if (status) {
    query = query.eq('status', status);
  }

  const { data, error } = await query;
  if (error) throw error;
  return data || [];
}

export async function getContribution(id: string): Promise<Contribution | null> {
  const { data, error } = await supabase
    .from('contributions')
    .select('*')
    .eq('id', id)
    .single();

  if (error) {
    if (error.code === 'PGRST116') return null;
    throw error;
  }
  return data;
}

export async function createContribution(input: {
  target_person: string;
  change_type: Contribution['change_type'];
  changes: Record<string, unknown>;
  reason?: string;
}): Promise<Contribution> {
  const { data, error } = await supabase.rpc('create_contribution', {
    target_id: input.target_person,
    change_type: input.change_type,
    changes: input.changes,
    reason: input.reason ?? null,
  });

  if (error) throw error;
  return data;
}

export async function reviewContribution(
  id: string,
  status: 'approved' | 'rejected',
  reviewerId: string,
  reviewNotes?: string
): Promise<Contribution> {
  void reviewerId;
  const { data, error } = await supabase.rpc('admin_review_contribution', {
    contribution_id: id,
    status,
    review_notes: reviewNotes ?? null,
  });

  if (error) throw error;
  return data;
}

export async function getContributionsByPerson(personId: string): Promise<Contribution[]> {
  const { data, error } = await supabase
    .from('contributions')
    .select('*')
    .eq('target_person', personId)
    .order('created_at', { ascending: false });

  if (error) throw error;
  return data || [];
}

// ═══════════════════════════════════════════════════════════════════════════
// Media
// ═══════════════════════════════════════════════════════════════════════════

export async function getMediaByPerson(personId: string): Promise<Media[]> {
  const { data, error } = await supabase
    .from('media')
    .select('*')
    .eq('person_id', personId)
    .order('sort_order', { ascending: true });

  if (error) throw error;
  return data || [];
}

export async function createMedia(input: CreateMediaInput): Promise<Media> {
  const { data, error } = await supabase
    .from('media')
    .insert(input)
    .select()
    .single();

  if (error) throw error;
  return data;
}

export async function updateMedia(id: string, input: Partial<CreateMediaInput>): Promise<Media> {
  const { data, error } = await supabase
    .from('media')
    .update(input)
    .eq('id', id)
    .select()
    .single();

  if (error) throw error;
  return data;
}

export async function deleteMedia(id: string): Promise<void> {
  const { error } = await supabase
    .from('media')
    .delete()
    .eq('id', id);

  if (error) throw error;
}

export async function setPrimaryMedia(personId: string, mediaId: string): Promise<void> {
  // Reset all, then set target. If step 2 fails, restore the previous primary.
  const { data: previousPrimary } = await supabase
    .from('media')
    .select('id')
    .eq('person_id', personId)
    .eq('is_primary', true)
    .maybeSingle();

  const { error: resetError } = await supabase
    .from('media')
    .update({ is_primary: false })
    .eq('person_id', personId);

  if (resetError) throw resetError;

  const { error: setError } = await supabase
    .from('media')
    .update({ is_primary: true })
    .eq('id', mediaId);

  if (setError) {
    // Restore previous primary on failure
    if (previousPrimary) {
      await supabase.from('media').update({ is_primary: true }).eq('id', previousPrimary.id);
    }
    throw setError;
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Recent Activities (aggregated from multiple tables)
// ═══════════════════════════════════════════════════════════════════════════

export async function getRecentActivities(limit = 15): Promise<RecentActivity[]> {
  const activities: RecentActivity[] = [];

  // 1. Recently added/updated people
  const { data: recentPeople } = await supabase
    .from('people_visible')
    .select('id, display_name, created_at, updated_at')
    .order('updated_at', { ascending: false })
    .limit(5);

  if (recentPeople) {
    for (const p of recentPeople) {
      const isNew = p.created_at === p.updated_at;
      activities.push({
        id: `person-${p.id}`,
        type: isNew ? 'person_added' : 'person_updated',
        title: isNew ? `Thêm thành viên: ${p.display_name}` : `Cập nhật: ${p.display_name}`,
        timestamp: p.updated_at,
        link: `/people/${p.id}`,
      });
    }
  }

  // 2. Recent contributions
  const { data: recentContribs } = await supabase
    .from('contributions')
    .select('id, target_person, change_type, changes, status, created_at')
    .order('created_at', { ascending: false })
    .limit(5);

  // 3. Recent events
  const { data: recentEvents } = await supabase
    .from('events')
    .select('id, title, event_type, created_at')
    .order('created_at', { ascending: false })
    .limit(5);

  if (recentEvents) {
    for (const e of recentEvents) {
      activities.push({
        id: `event-${e.id}`,
        type: 'event',
        title: `Sự kiện: ${e.title}`,
        timestamp: e.created_at,
        link: '/events',
      });
    }
  }

  // 4. Recent achievements
  const { data: recentAchievements } = await supabase
    .from('achievements')
    .select('id, person_id, title, created_at')
    .order('created_at', { ascending: false })
    .limit(5);

  const relatedPersonIds = [
    ...(recentContribs ?? []).map((contribution) => contribution.target_person),
    ...(recentAchievements ?? []).map((achievement) => achievement.person_id),
  ].filter((id): id is string => Boolean(id));

  const personNames = new Map<string, string>();
  if (relatedPersonIds.length > 0) {
    const { data: visiblePeople } = await supabase
      .from('people_visible')
      .select('id, display_name')
      .in('id', [...new Set(relatedPersonIds)]);

    for (const person of visiblePeople ?? []) {
      personNames.set(person.id, person.display_name);
    }
  }

  if (recentContribs) {
    for (const contribution of recentContribs) {
      const personName = contribution.target_person
        ? personNames.get(contribution.target_person) ?? 'Không rõ'
        : 'Không rõ';
      const statusLabel = contribution.status === 'approved'
        ? 'đã duyệt'
        : contribution.status === 'rejected'
          ? 'bị từ chối'
          : 'chờ duyệt';
      const changedFields = Object.keys(contribution.changes ?? {});
      const changeLabel = contribution.change_type === 'update'
        ? `sửa ${changedFields.join(', ') || 'thông tin'}`
        : contribution.change_type === 'delete'
          ? 'xóa'
          : 'thêm mới';
      activities.push({
        id: `contrib-${contribution.id}`,
        type: 'contribution',
        title: `Đề xuất ${changeLabel} của ${personName}`,
        description: `Trạng thái: ${statusLabel}`,
        timestamp: contribution.created_at,
        link: '/contributions',
      });
    }
  }

  if (recentAchievements) {
    for (const achievement of recentAchievements) {
      const personName = personNames.get(achievement.person_id) ?? '';
      activities.push({
        id: `achievement-${achievement.id}`,
        type: 'achievement',
        title: `Vinh danh: ${achievement.title}`,
        description: personName ? `Dành cho ${personName}` : undefined,
        timestamp: achievement.created_at,
        link: '/achievements',
      });
    }
  }

  // 5. Recent fund transactions
  const { data: recentFund } = await supabase
    .from('fund_transactions')
    .select('id, description, amount, type, created_at')
    .order('created_at', { ascending: false })
    .limit(5);

  if (recentFund) {
    for (const f of recentFund) {
      const amountFormatted = new Intl.NumberFormat('vi-VN').format(f.amount);
      const label = f.type === 'income' ? 'Thu' : 'Chi';
      activities.push({
        id: `fund-${f.id}`,
        type: 'fund',
        title: `${label}: ${amountFormatted}đ`,
        description: f.description || undefined,
        timestamp: f.created_at,
        link: '/fund',
      });
    }
  }

  // 6. Recent clan articles
  const { data: recentArticles } = await supabase
    .from('clan_articles')
    .select('id, title, category, created_at')
    .order('created_at', { ascending: false })
    .limit(5);

  if (recentArticles) {
    for (const a of recentArticles) {
      activities.push({
        id: `article-${a.id}`,
        type: 'article',
        title: `Hương ước: ${a.title}`,
        timestamp: a.created_at,
        link: '/charter',
      });
    }
  }

  // Sort all by timestamp desc, return top N
  activities.sort((a, b) => new Date(b.timestamp).getTime() - new Date(a.timestamp).getTime());
  return activities.slice(0, limit);
}
