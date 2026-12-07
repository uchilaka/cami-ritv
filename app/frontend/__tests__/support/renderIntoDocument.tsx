import { act, ReactElement } from 'react';
import { createRoot, Root } from 'react-dom/client';

// No @testing-library in this repo, so render with react-dom directly.
// React only flushes act() work when this flag is set.
(
  globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }
).IS_REACT_ACT_ENVIRONMENT = true;

export interface Rendered {
  container: HTMLDivElement;
  root: Root;
  unmount: () => void;
}

export const renderIntoDocument = (element: ReactElement): Rendered => {
  const container = document.createElement('div');
  document.body.appendChild(container);
  const root = createRoot(container);
  act(() => root.render(element));
  return {
    container,
    root,
    unmount: () => {
      act(() => root.unmount());
      container.remove();
    },
  };
};

export const click = (el: Element | null) => {
  if (!el) throw new Error('click target not found');
  act(() => {
    el.dispatchEvent(new MouseEvent('click', { bubbles: true }));
  });
};
