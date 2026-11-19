'use client';

import { useState, type ReactNode } from 'react';
import { arabicIncludes } from '@/lib/arabic';
import { Empty, inputCls } from '@/components/ui';

export interface ProgramEntry {
  id: string;
  type: string;
  active: boolean;
  /** نص البحث: الاسم والمنهج والوصف والفئة */
  text: string;
  /** المراكز المسموح لها */
  allowed: string[];
  node: ReactNode;
}

const KINDS = [
  ['all', 'الكل'],
  ['hifz', 'حلقات التحفيظ'],
  ['course', 'الدورات'],
] as const;

const GROUP_TITLE: Record<string, string> = { hifz: 'برامج حلقات التحفيظ', course: 'برامج الدورات' };

/** تصفح البرامج: بحث بالاسم، وتصفية بالنوع والمركز والحالة، وتجميع بالنوع مع عدّاد لكل مجموعة. */
export function ProgramsBrowser({ entries, centers }: { entries: ProgramEntry[]; centers: { id: string; name: string }[] }) {
  const [q, setQ] = useState('');
  const [kind, setKind] = useState<string>('all');
  const [center, setCenter] = useState('');
  const [status, setStatus] = useState<'all' | 'active' | 'off'>('active');
  const needle = q.trim().toLowerCase();
  const list = entries.filter(
    (e) =>
      (kind === 'all' || e.type === kind) &&
      (!center || e.allowed.includes(center)) &&
      (status === 'all' || (status === 'active' ? e.active : !e.active)) &&
      (!needle || arabicIncludes(e.text, needle)),
  );
  const chip = (on: boolean) => `rounded-full border px-3.5 py-1.5 text-xs font-bold transition ${on ? 'border-gold bg-gold-50 text-primary-container' : 'border-line bg-white text-ink-muted hover:bg-navy-50'}`;
  return (
    <div>
      <div className="mb-5 space-y-3 rounded-2xl border border-line bg-white p-4 shadow-card">
        <input type="search" value={q} onChange={(e) => setQ(e.target.value)} placeholder={`ابحث بين ${entries.length} برنامجاً بالاسم أو المنهج…`} aria-label="بحث في البرامج" className={inputCls} />
        <div className="flex flex-wrap items-center gap-2">
          {KINDS.map(([k, label]) => (
            <button key={k} type="button" aria-pressed={kind === k} onClick={() => setKind(k)} className={chip(kind === k)}>
              {label}
            </button>
          ))}
          <span className="mx-1 h-5 w-px bg-line" aria-hidden="true" />
          {([['active', 'النشطة'], ['off', 'الموقوفة'], ['all', 'كل الحالات']] as const).map(([s, label]) => (
            <button key={s} type="button" aria-pressed={status === s} onClick={() => setStatus(s)} className={chip(status === s)}>
              {label}
            </button>
          ))}
          <select value={center} onChange={(e) => setCenter(e.target.value)} aria-label="تصفية بالمركز" className={`${inputCls} h-9 w-auto min-w-40 text-xs`}>
            <option value="">كل المراكز</option>
            {centers.map((c) => (
              <option key={c.id} value={c.id}>
                {c.name}
              </option>
            ))}
          </select>
        </div>
        <p className="text-xs text-ink-muted" aria-live="polite">
          {list.length} من {entries.length} برنامجاً
        </p>
      </div>

      {list.length ? (
        <div className="space-y-8">
          {(['hifz', 'course'] as const).map((t) => {
            const items = list.filter((e) => e.type === t);
            return items.length ? (
              <section key={t}>
                <h2 className="mb-3 text-lg font-extrabold text-primary-container">
                  {GROUP_TITLE[t]} <span className="text-sm font-bold text-ink-muted">({items.length})</span>
                </h2>
                <div className="grid gap-4 xl:grid-cols-2">
                  {items.map((e) => (
                    <div key={e.id}>{e.node}</div>
                  ))}
                </div>
              </section>
            ) : null;
          })}
        </div>
      ) : (
        <Empty>لا برامج مطابقة. غيّر البحث أو الفلاتر.</Empty>
      )}
    </div>
  );
}
