import type { Person } from '@/types';

type ContactProjection = Pick<Person, 'phone' | 'email' | 'address'>;

interface ContactField {
  value: string | null;
  masked: boolean;
}

function projectedField(value: string | null | undefined): ContactField {
  const projectedValue = value?.trim() || null;
  return { value: projectedValue, masked: projectedValue === null };
}

export function getContactDisplay(person: ContactProjection) {
  return {
    phone: projectedField(person.phone),
    email: projectedField(person.email),
    address: projectedField(person.address),
  };
}
