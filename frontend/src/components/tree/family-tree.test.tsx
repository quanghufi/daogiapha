import { render } from '@testing-library/react';
import { describe, expect, it, vi } from 'vitest';
import { PersonCard } from './family-tree';
import type { TreePerson } from '@/types';

const person: TreePerson = {
  id: '11111111-1111-4111-8111-111111111111',
  display_name: 'Nguyễn Văn An',
  gender: 1,
  generation: 1,
  is_living: true,
  is_patrilineal: true,
  chi: 1,
  avatar_url: null,
  birth_year: 1950,
  death_year: undefined,
};

const node = {
  person,
  x: 0,
  y: 0,
  isCollapsed: false,
  hasChildren: false,
  isVisible: true,
};

describe('PersonCard', () => {
  it('keeps a stable hook order when zoom changes across every level', () => {
    const onSelect = vi.fn();
    const onToggleCollapse = vi.fn();
    const onResize = vi.fn();
    const consoleError = vi.spyOn(console, 'error').mockImplementation(() => undefined);

    const { rerender } = render(
      <PersonCard
        node={node}
        zoomLevel="mini"
        isSelected={false}
        onSelect={onSelect}
        onToggleCollapse={onToggleCollapse}
      />,
    );

    expect(() => {
      rerender(
        <PersonCard
          node={node}
          zoomLevel="compact"
          isSelected={false}
          onSelect={onSelect}
          onToggleCollapse={onToggleCollapse}
        />,
      );
      rerender(
        <PersonCard
          node={node}
          zoomLevel="full"
          isSelected={false}
          onSelect={onSelect}
          onToggleCollapse={onToggleCollapse}
          onResize={onResize}
        />,
      );
      rerender(
        <PersonCard
          node={node}
          zoomLevel="mini"
          isSelected={false}
          onSelect={onSelect}
          onToggleCollapse={onToggleCollapse}
        />,
      );
    }).not.toThrow();

    expect(consoleError).not.toHaveBeenCalledWith(
      expect.stringContaining('Rendered more hooks than during the previous render'),
    );
    expect(consoleError).not.toHaveBeenCalledWith(
      expect.stringContaining('Rendered fewer hooks than expected'),
    );
    consoleError.mockRestore();
  });
});
