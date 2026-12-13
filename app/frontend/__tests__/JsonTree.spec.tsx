import React from 'react';
import JsonTree from '@/components/JsonTree';
import {
  click,
  Rendered,
  renderIntoDocument,
} from './support/renderIntoDocument';

const toggleFor = (container: Element, key: string) =>
  container.querySelector<HTMLButtonElement>(`button[data-json-key="${key}"]`);

describe('JsonTree', () => {
  let rendered: Rendered | undefined;
  afterEach(() => rendered?.unmount());

  it('renders primitives with their JSON type', () => {
    rendered = renderIntoDocument(
      <JsonTree data={{ name: 'Acme', total: 9.99, paid: false, note: null }} />
    );
    // Read the attribute rather than select on it: jsdom's selector engine
    // matches [data-json-type="null"] against unrelated ancestors.
    const byType: Record<string, string | null> = {};
    rendered.container.querySelectorAll('span[data-json-type]').forEach(el => {
      byType[el.getAttribute('data-json-type') ?? ''] = el.textContent;
    });
    expect(byType).toEqual({
      string: '"Acme"',
      number: '9.99',
      boolean: 'false',
      null: 'null',
    });
  });

  it('summarises a collapsed object and toggles its children', () => {
    rendered = renderIntoDocument(
      <JsonTree
        data={{ billing: { city: 'Lagos', zip: '100001' } }}
        defaultExpandDepth={1}
      />
    );
    const { container } = rendered;
    const toggle = toggleFor(container, 'billing');
    expect(toggle?.getAttribute('aria-expanded')).toBe('false');
    expect(toggle?.textContent).toContain('{2 keys}');
    expect(container.textContent).not.toContain('Lagos');

    click(toggle);
    expect(toggle?.getAttribute('aria-expanded')).toBe('true');
    expect(container.textContent).toContain('Lagos');

    click(toggle);
    expect(container.textContent).not.toContain('Lagos');
  });

  it('summarises arrays by item count', () => {
    rendered = renderIntoDocument(
      <JsonTree data={{ items: [1, 2, 3] }} defaultExpandDepth={1} />
    );
    expect(toggleFor(rendered.container, 'items')?.textContent).toContain(
      '[3 items]'
    );
  });

  it('starts nodes within defaultExpandDepth expanded', () => {
    rendered = renderIntoDocument(
      <JsonTree data={{ a: { b: { c: 'deep' } } }} defaultExpandDepth={2} />
    );
    const { container } = rendered;
    expect(toggleFor(container, 'a')?.getAttribute('aria-expanded')).toBe(
      'true'
    );
    expect(toggleFor(container, 'b')?.getAttribute('aria-expanded')).toBe(
      'false'
    );
    expect(container.textContent).not.toContain('deep');
  });

  it('expands and collapses every node from the toolbar', () => {
    rendered = renderIntoDocument(
      <JsonTree data={{ a: { b: { c: 'deep' } } }} defaultExpandDepth={0} />
    );
    const { container } = rendered;
    click(container.querySelector('button[data-json-action="expand-all"]'));
    expect(container.textContent).toContain('deep');
    click(container.querySelector('button[data-json-action="collapse-all"]'));
    expect(container.textContent).not.toContain('deep');
    expect(
      container.querySelectorAll('button[aria-expanded="true"]')
    ).toHaveLength(0);
  });

  it.each([
    ['empty object', {}, '{}'],
    ['empty array', [], '[]'],
    ['null', null, 'null'],
  ])('renders a root %s without a toggle', (_name, data, text) => {
    rendered = renderIntoDocument(<JsonTree data={data} />);
    const { container } = rendered;
    expect(container.querySelectorAll('button[aria-expanded]')).toHaveLength(0);
    expect(container.textContent).toContain(text);
  });

  it('renders markup inside strings as literal text', () => {
    rendered = renderIntoDocument(
      <JsonTree data={{ note: '<img src=x onerror=alert(1)>' }} />
    );
    const { container } = rendered;
    expect(container.querySelector('img')).toBeNull();
    expect(container.textContent).toContain('<img src=x onerror=alert(1)>');
  });
});
