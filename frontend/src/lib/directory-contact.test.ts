import { describe, expect, it } from 'vitest';
import { getContactDisplay } from './directory-contact';

describe('getContactDisplay', () => {
  it('shows every sensitive value exposed by people_visible without a client role check', () => {
    expect(getContactDisplay({
      phone: '0123',
      email: 'member@example.test',
      address: 'Ninh thôn',
    })).toEqual({
      phone: { value: '0123', masked: false },
      email: { value: 'member@example.test', masked: false },
      address: { value: 'Ninh thôn', masked: false },
    });
  });

  it('marks only null projection fields as masked', () => {
    expect(getContactDisplay({
      phone: '0123',
      email: null,
      address: null,
    })).toEqual({
      phone: { value: '0123', masked: false },
      email: { value: null, masked: true },
      address: { value: null, masked: true },
    });
  });

  it('keeps the public hometown visible when the sensitive address is masked', () => {
    expect(getContactDisplay({
      phone: null,
      email: null,
      address: null,
      hometown: 'Ninh thôn',
    }).address).toEqual({ value: 'Ninh thôn', masked: false });
  });
});
