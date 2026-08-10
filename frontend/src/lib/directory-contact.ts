import type { Person } from '@/types';

type ContactProjection = Pick<Person, 'phone' | 'email' | 'address' | 'hometown'>;

interface ContactField {
  value: string | null;
  masked: boolean;
}

function projectedField(value: string | null | undefined, fallback?: string | null): ContactField {
  const projectedValue = value?.trim() || fallback?.trim() || null;
  return { value: projectedValue, masked: projectedValue === null };
}

export function getContactDisplay(person: ContactProjection) {
  return {
    phone: projectedField(person.phone),
    email: projectedField(person.email),
    address: projectedField(person.address, person.hometown),
  };
}
