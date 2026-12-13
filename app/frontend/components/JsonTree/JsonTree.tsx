import React, { FC, useState } from 'react';

export type JsonValue =
  | string
  | number
  | boolean
  | null
  | JsonValue[]
  | { [key: string]: JsonValue };

type JsonContainer = JsonValue[] | { [key: string]: JsonValue };

/**
 * How the tree decides whether a node starts open. The toolbar's expand all /
 * collapse all buttons switch to a forced mode and remount the tree (see the
 * `generation` key below), so each node keeps its own toggle state without a
 * shared store.
 */
type ExpandMode =
  | { kind: 'depth'; depth: number }
  | { kind: 'all' }
  | { kind: 'none' };

const startsExpanded = (mode: ExpandMode, level: number) => {
  if (mode.kind === 'all') return true;
  if (mode.kind === 'none') return false;
  return level < mode.depth;
};

const isContainer = (value: JsonValue): value is JsonContainer =>
  value !== null && typeof value === 'object';

const entriesOf = (value: JsonContainer): [string, JsonValue][] =>
  Array.isArray(value)
    ? value.map((item, index) => [String(index), item])
    : Object.entries(value);

const summaryOf = (value: JsonContainer) => {
  const count = entriesOf(value).length;
  if (Array.isArray(value))
    return `[${count} ${count === 1 ? 'item' : 'items'}]`;
  return `{${count} ${count === 1 ? 'key' : 'keys'}}`;
};

const primitiveClasses: Record<string, string> = {
  string: 'text-green-700 dark:text-green-400',
  number: 'text-blue-700 dark:text-blue-400',
  boolean: 'text-purple-700 dark:text-purple-400',
  null: 'text-gray-500 dark:text-gray-400 italic',
};

const Primitive: FC<{ value: string | number | boolean | null }> = ({
  value,
}) => {
  const type = value === null ? 'null' : typeof value;
  // JSON.stringify quotes strings the way the old textarea showed them. React
  // renders the result as a text node, so markup in vendor data stays inert.
  return (
    <span data-json-type={type} className={primitiveClasses[type]}>
      {JSON.stringify(value)}
    </span>
  );
};

const KeyLabel: FC<{ name?: string }> = ({ name }) =>
  name === undefined ? null : (
    <span className="text-gray-900 dark:text-gray-100 font-medium">
      {name}:{' '}
    </span>
  );

interface NodeProps {
  name?: string;
  value: JsonValue;
  level: number;
  mode: ExpandMode;
}

const JsonNode: FC<NodeProps> = ({ name, value, level, mode }) => {
  const [expanded, setExpanded] = useState(() => startsExpanded(mode, level));

  if (!isContainer(value)) {
    return (
      <li>
        <KeyLabel name={name} />
        <Primitive value={value} />
      </li>
    );
  }

  const entries = entriesOf(value);
  // An empty container has nothing to reveal, so it gets no toggle.
  if (entries.length === 0) {
    return (
      <li>
        <KeyLabel name={name} />
        <span className="text-gray-500 dark:text-gray-400">
          {Array.isArray(value) ? '[]' : '{}'}
        </span>
      </li>
    );
  }

  return (
    <li>
      <button
        type="button"
        data-json-key={name}
        aria-expanded={expanded}
        onClick={() => setExpanded(open => !open)}
        className="text-left rounded-sm hover:bg-gray-100 dark:hover:bg-gray-600 focus:outline-none focus:ring-2 focus:ring-brand-500"
      >
        <span aria-hidden="true" className="inline-block w-4 text-gray-500">
          {expanded ? '▾' : '▸'}
        </span>
        <KeyLabel name={name} />
        <span className="text-gray-500 dark:text-gray-400">
          {summaryOf(value)}
        </span>
      </button>
      {expanded && (
        <ul className="pl-5 border-l border-gray-200 dark:border-gray-600 ml-1.5">
          {entries.map(([childName, child]) => (
            <JsonNode
              key={childName}
              name={childName}
              value={child}
              level={level + 1}
              mode={mode}
            />
          ))}
        </ul>
      )}
    </li>
  );
};

export interface JsonTreeProps {
  data: JsonValue;
  /** Accessible name for the tree, e.g. "Payments". */
  label?: string;
  /** Levels open on first render: 0 shows only the root summary. */
  defaultExpandDepth?: number;
}

const toolbarButtonClasses =
  'px-2 py-1 text-xs rounded-sm border border-gray-300 dark:border-gray-600 hover:bg-gray-100 dark:hover:bg-gray-600 focus:outline-none focus:ring-2 focus:ring-brand-500';

const JsonTree: FC<JsonTreeProps> = ({
  data,
  label,
  defaultExpandDepth = 1,
}) => {
  const [mode, setMode] = useState<ExpandMode>({
    kind: 'depth',
    depth: defaultExpandDepth,
  });
  // Bumped on every toolbar click so the tree remounts and each node re-reads
  // its starting state from the new mode.
  const [generation, setGeneration] = useState(0);
  const apply = (next: ExpandMode) => {
    setMode(next);
    setGeneration(n => n + 1);
  };

  return (
    <div
      role="group"
      aria-label={label}
      className="p-2.5 w-full text-sm font-mono text-gray-900 bg-gray-50 rounded-lg border border-gray-300 dark:bg-gray-700 dark:border-gray-600 dark:text-white overflow-x-auto"
    >
      {isContainer(data) && entriesOf(data).length > 0 && (
        <div className="flex gap-2 mb-2 font-sans">
          <button
            type="button"
            data-json-action="expand-all"
            onClick={() => apply({ kind: 'all' })}
            className={toolbarButtonClasses}
          >
            Expand all
          </button>
          <button
            type="button"
            data-json-action="collapse-all"
            onClick={() => apply({ kind: 'none' })}
            className={toolbarButtonClasses}
          >
            Collapse all
          </button>
        </div>
      )}
      <ul key={generation}>
        <JsonNode value={data} level={0} mode={mode} />
      </ul>
    </div>
  );
};

export default JsonTree;
