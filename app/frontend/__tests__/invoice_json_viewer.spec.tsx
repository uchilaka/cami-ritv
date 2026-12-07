import { act } from 'react';
import { mountJsonViewers } from '@/entrypoints/invoice_json_viewer';
import './support/renderIntoDocument';

const fallback = '<textarea readonly>raw</textarea>';

const containerWith = (payload: string, label = 'Payments') => {
  const el = document.createElement('div');
  el.setAttribute('data-json-viewer', payload);
  el.setAttribute('data-json-viewer-label', label);
  el.innerHTML = fallback;
  document.body.appendChild(el);
  return el;
};

describe('mountJsonViewers', () => {
  afterEach(() => {
    document.body.innerHTML = '';
  });

  it('replaces the fallback with a tree for each valid payload', () => {
    const first = containerWith(JSON.stringify({ city: 'Lagos' }));
    const second = containerWith(JSON.stringify([1, 2]));
    let mounted = 0;
    act(() => {
      mounted = mountJsonViewers(document);
    });
    expect(mounted).toBe(2);
    expect(first.querySelector('textarea')).toBeNull();
    expect(
      first.querySelector('[role="group"]')?.getAttribute('aria-label')
    ).toBe('Payments');
    expect(first.textContent).toContain('Lagos');
    expect(second.querySelector('textarea')).toBeNull();
  });

  it('leaves the fallback in place when the payload is not JSON', () => {
    const broken = containerWith('{not json');
    let mounted = 0;
    act(() => {
      mounted = mountJsonViewers(document);
    });
    expect(mounted).toBe(0);
    expect(broken.querySelector('textarea')?.textContent).toBe('raw');
    expect(broken.querySelector('[role="group"]')).toBeNull();
  });
});
