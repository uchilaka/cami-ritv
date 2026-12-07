import { act } from 'react';
import {
  mountJsonViewers,
  unmountJsonViewers,
} from '@/entrypoints/invoice_json_viewer';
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
    act(() => unmountJsonViewers());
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

  it('unmounts before Turbo caches the page so a restored snapshot remounts', () => {
    const container = containerWith(JSON.stringify({ city: 'Lagos' }));
    act(() => {
      mountJsonViewers(document);
    });
    act(() => {
      document.dispatchEvent(new Event('turbo:before-cache'));
    });
    expect(container.dataset.jsonViewerMounted).toBeUndefined();
    expect(container.querySelector('[role="group"]')).toBeNull();

    let mounted = 0;
    act(() => {
      mounted = mountJsonViewers(document);
    });
    expect(mounted).toBe(1);
    expect(container.textContent).toContain('Lagos');
  });

  it('unmountJsonViewers is a no-op when nothing is mounted', () => {
    expect(() => unmountJsonViewers()).not.toThrow();
  });
});
