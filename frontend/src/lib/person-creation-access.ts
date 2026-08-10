import type { Profile } from '@/types';

type CreationProfile = Pick<Profile, 'role' | 'is_verified' | 'is_suspended'>;

export function canAccessPersonCreationForm(profile: CreationProfile | null): boolean {
  return Boolean(
    profile
      && (profile.role === 'admin' || profile.role === 'editor')
      && profile.is_verified
      && !profile.is_suspended,
  );
}
