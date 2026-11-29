'use client';

import { createContext, Suspense, use, type ReactNode } from 'react';
import { StudentCreateForm } from '../StudentCreateForm';

type Center = { id: string; name: string };
const Centers = createContext<Promise<Center[]> | null>(null);

export function RosterCenters({ centers, children }: { centers: Promise<Center[]>; children: ReactNode }) {
  return <Centers.Provider value={centers}>{children}</Centers.Provider>;
}

function useCenters() {
  const centers = use(Centers);
  if (!centers) throw new Error('RosterCenters provider missing');
  return use(centers);
}

type FilterProps = { selected?: string; className: string };

function LoadedFilter({ selected, className }: FilterProps) {
  const centers = useCenters();
  return (
    <select key={selected ?? ''} aria-label="المركز" name="center" defaultValue={selected ?? ''} className={className}>
      <option value="">كل المراكز</option>
      {centers.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
    </select>
  );
}

export function CenterFilter(props: FilterProps) {
  return (
    <Suspense fallback={<>
      <input type="hidden" name="center" value={props.selected ?? ''} />
      <select disabled aria-label="المركز" className={props.className}><option>تحميل المراكز…</option></select>
    </>}>
      <LoadedFilter {...props} />
    </Suspense>
  );
}

export function CreateInCenter({ allowed, defaultCenterId, children }: {
  allowed: 'all' | string[];
  defaultCenterId?: string;
  children?: ReactNode;
}) {
  const centers = useCenters().filter((c) => allowed === 'all' || allowed.includes(c.id));
  if (!centers.length) return null;
  return children ?? <div className="mb-5"><StudentCreateForm centers={centers} defaultCenterId={defaultCenterId} /></div>;
}
