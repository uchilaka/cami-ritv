import React, { act } from 'react';
import { createRoot, Root } from 'react-dom/client';
import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
import InvoiceSearchInput from '../InvoiceSearchInput';

const updateSearchParams = vi.fn();

vi.mock('../../InvoiceProvider', () => ({
  useInvoiceContext: () => ({ updateSearchParams }),
}));

// React only flushes act() warnings-free when this flag is set
(
  globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }
).IS_REACT_ACT_ENVIRONMENT = true;

describe('InvoiceSearchInput', () => {
  let container: HTMLDivElement;
  let root: Root;

  const input = () =>
    container.querySelector<HTMLInputElement>('#table-search-accounts')!;
  const clearButton = () =>
    container.querySelector<HTMLButtonElement>(
      'button[aria-label="Clear search"]'
    );

  // Drives a controlled input the way a user would: React tracks the last
  // value it set, so the value must go through the native setter for React
  // to see a change.
  const typeInto = (el: HTMLInputElement, value: string) => {
    // eslint-disable-next-line @typescript-eslint/unbound-method -- invoked with .call(el) below
    const setter = Object.getOwnPropertyDescriptor(
      HTMLInputElement.prototype,
      'value'
    )!.set!;
    act(() => {
      setter.call(el, value);
      el.dispatchEvent(new Event('input', { bubbles: true }));
    });
  };

  beforeEach(() => {
    vi.useFakeTimers();
    updateSearchParams.mockClear();
    container = document.createElement('div');
    document.body.appendChild(container);
    root = createRoot(container);
    act(() => root.render(<InvoiceSearchInput />));
  });

  afterEach(() => {
    act(() => root.unmount());
    container.remove();
    vi.useRealTimers();
  });

  it('does not show the clear button when the input is empty', () => {
    expect(clearButton()).toBeNull();
  });

  it('shows the clear button once there is text', () => {
    typeInto(input(), 'abc');
    expect(clearButton()).not.toBeNull();
  });

  it('clicking clear empties the input, hides the button and resets the search', () => {
    typeInto(input(), 'abc');
    act(() => {
      vi.advanceTimersByTime(1000);
    });
    expect(updateSearchParams).toHaveBeenLastCalledWith({ q: 'abc' });

    act(() => clearButton()!.click());

    expect(input().value).toBe('');
    expect(clearButton()).toBeNull();
    expect(updateSearchParams).toHaveBeenLastCalledWith({ q: '' });
    expect(document.activeElement).toBe(input());
  });

  it('clearing cancels a pending debounced search', () => {
    typeInto(input(), 'abc');
    act(() => clearButton()!.click());
    act(() => {
      vi.advanceTimersByTime(2000);
    });

    expect(updateSearchParams).toHaveBeenCalledTimes(1);
    expect(updateSearchParams).toHaveBeenCalledWith({ q: '' });
  });
});
