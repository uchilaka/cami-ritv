import React, { useEffect, useMemo, useRef, useState } from 'react';
import debounce from 'lodash.debounce';
import MagnifyingGlassIcon from './MagnifyingGlassIcon';
import SpinnerIcon from './SpinnerIcon';
import XMarkIcon from './XMarkIcon';
import { useInvoiceContext } from '../InvoiceProvider';
import LiveApiSwitch from './LiveApiSwitch';

const InvoiceSearchInput = () => {
  const [userIsTyping, setUserIsTyping] = useState(false);
  const [query, setQuery] = useState('');
  const inputRef = useRef<HTMLInputElement>(null);
  /**
   * TODO: Show tooltip hint (on hover) if live search is disabled
   *
   * For live search, review the (PayPal) invoice search docs:
   * https://developer.paypal.com/docs/api/invoicing/v2/#invoices_search-invoices
   */
  const liveSearchEnabled = false;

  const { updateSearchParams } = useInvoiceContext();
  // InvoiceProvider builds a new updateSearchParams on every render, and it
  // closes over the current searchParams. Read it through a ref so the
  // debounced search below always calls the latest one without being
  // rebuilt (rebuilding would cancel a search the user is waiting on).
  const updateSearchParamsRef = useRef(updateSearchParams);
  updateSearchParamsRef.current = updateSearchParams;

  // Memoized so the same debounced function survives re-renders: the input
  // is controlled now, so it re-renders on every keystroke, and clearing
  // needs to cancel() whatever search is still pending.
  const runSearch = useMemo(
    () =>
      debounce((q: string) => {
        setUserIsTyping(false);
        if (q.length >= 1) {
          console.debug(`Searching for invoices with: ${q}`);
          updateSearchParamsRef.current({ q });
        } else {
          console.debug('Resetting search params');
          updateSearchParamsRef.current({ q: '' });
        }
      }, 1000),
    []
  );

  useEffect(() => () => runSearch.cancel(), [runSearch]);

  const handleChange = ({ target }: React.ChangeEvent<HTMLInputElement>) => {
    setQuery(target.value);
    runSearch(target.value);
  };

  const handleClear = () => {
    // Cancel first, or a search queued for the old text would fire after
    // the reset and bring its results back.
    runSearch.cancel();
    setQuery('');
    setUserIsTyping(false);
    updateSearchParams({ q: '' });
    inputRef.current?.focus();
  };

  return (
    <div className="flex flex-row justify-end space-x-2">
      <LiveApiSwitch disabled={!liveSearchEnabled} />
      <div>
        <label htmlFor="table-search-accounts" className="sr-only">
          Search
        </label>
        <div className="relative">
          <div className="absolute inset-y-0 rtl:inset-r-0 start-0 flex items-center ps-3 pointer-events-none">
            {userIsTyping ? <SpinnerIcon /> : <MagnifyingGlassIcon />}
          </div>
          {/* TODO: Use i18n for invoice placeholder */}
          <input
            ref={inputRef}
            type="text"
            id="table-search-accounts"
            className="block p-2 ps-10 pe-10 text-sm text-gray-900 border border-gray-300 rounded-lg w-80 bg-gray-50 focus:ring-blue-500 focus:border-blue-500 dark:bg-gray-700 dark:border-gray-600 dark:placeholder-gray-400 dark:text-white dark:focus:ring-blue-500 dark:focus:border-blue-500"
            placeholder="Search for invoices..."
            value={query}
            onKeyDownCapture={() => setUserIsTyping(true)}
            onChange={handleChange}
          />
          {query !== '' && (
            // TODO: Use i18n for the clear button label
            <button
              type="button"
              aria-label="Clear search"
              className="absolute inset-y-0 end-0 flex items-center pe-3 text-gray-500 hover:text-gray-900 focus:outline-none focus-visible:text-gray-900 dark:text-gray-400 dark:hover:text-white dark:focus-visible:text-white"
              onClick={handleClear}
            >
              <XMarkIcon />
            </button>
          )}
        </div>
      </div>
    </div>
  );
};

export default InvoiceSearchInput;
