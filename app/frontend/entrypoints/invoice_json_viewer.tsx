import { createElement } from 'react';
import { createRoot, Root } from 'react-dom/client';
import JsonTree, { JsonValue } from '@/components/JsonTree';

const MOUNTED = 'jsonViewerMounted';
const roots = new Map<HTMLElement, Root>();

/**
 * Upgrades every `[data-json-viewer]` container rendered by
 * `shared/_json-viewer.html.erb` into an interactive JsonTree. The container
 * ships with a readonly textarea inside it, so a payload that fails to parse
 * (or a page without this script) still shows the raw JSON.
 *
 * Returns how many containers were mounted on this call.
 */
export const mountJsonViewers = (root: ParentNode = document): number => {
  let mounted = 0;
  root
    .querySelectorAll<HTMLElement>('[data-json-viewer]')
    .forEach(container => {
      if (container.dataset[MOUNTED]) return;

      let data: JsonValue;
      try {
        data = JSON.parse(container.dataset.jsonViewer ?? '') as JsonValue;
      } catch (error) {
        console.warn(
          'invoice_json_viewer: payload is not JSON, keeping fallback',
          {
            id: container.id,
            error,
          }
        );
        return;
      }

      container.dataset[MOUNTED] = 'true';
      container.replaceChildren();
      const root = createRoot(container);
      roots.set(container, root);
      root.render(
        createElement(JsonTree, {
          data,
          label: container.dataset.jsonViewerLabel,
        })
      );
      mounted += 1;
    });
  return mounted;
};

/**
 * Tears down every tree this module mounted and clears the mounted flag.
 * Turbo snapshots the DOM for its back/forward cache; a snapshot taken with a
 * live tree would restore dead markup that the next scan skips as mounted.
 */
export const unmountJsonViewers = (): void => {
  roots.forEach((root, container) => {
    root.unmount();
    delete container.dataset[MOUNTED];
  });
  roots.clear();
};

mountJsonViewers();
// A module script runs once per document, but Turbo Drive swaps the body
// without reloading it, so re-scan after each visit.
document.addEventListener('turbo:load', () => mountJsonViewers());
document.addEventListener('turbo:before-cache', unmountJsonViewers);
