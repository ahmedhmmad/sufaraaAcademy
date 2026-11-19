'use client';

import { Fragment, useState, type ReactNode } from 'react';
import { arabicIncludes } from '@/lib/arabic';
import { inputCls } from '@/components/ui';

export interface CollapsibleItem {
  key: string;
  /** نص البحث (الاسم والمعلم وغيرهما) */
  text: string;
  /** عنصر <li> كامل */
  node: ReactNode;
}

/**
 * قائمة بحدّ عرض: يظهر أول `limit` عنصراً ويتمدد الباقي بزر، ومع كثرة العناصر يظهر حقل بحث.
 * تُحسب العناصر على الخادم وتُمرَّر جاهزة، فلا تتكرر منطق العرض.
 */
export function CollapsibleList({ items, limit = 5, noun = 'عنصراً', listClass = 'divide-y divide-line-soft' }: { items: CollapsibleItem[]; limit?: number; noun?: string; listClass?: string }) {
  const [open, setOpen] = useState(false);
  const [q, setQ] = useState('');
  const needle = q.trim().toLowerCase();
  const filtered = needle ? items.filter((i) => arabicIncludes(i.text, needle)) : items;
  const shown = open || needle ? filtered : filtered.slice(0, limit);
  const hidden = filtered.length - shown.length;
  return (
    <div>
      {items.length > limit ? (
        <input
          type="search"
          value={q}
          onChange={(e) => setQ(e.target.value)}
          placeholder={`ابحث بين ${items.length} ${noun}…`}
          aria-label="بحث في القائمة"
          className={`${inputCls} mb-2 h-10`}
        />
      ) : null}
      {shown.length ? <ul className={listClass}>{shown.map((i) => <Fragment key={i.key}>{i.node}</Fragment>)}</ul> : <p className="py-4 text-center text-sm text-ink-muted">لا نتائج مطابقة.</p>}
      {items.length > limit && !needle ? (
        <button type="button" onClick={() => setOpen((v) => !v)} aria-expanded={open} className="mt-2 w-full rounded-xl border border-dashed border-gold/50 bg-gold-50/50 py-2 text-xs font-bold text-primary-container transition hover:bg-gold-100">
          {open ? 'إخفاء الباقي' : `عرض ${hidden} ${noun} أخرى`}
        </button>
      ) : null}
    </div>
  );
}
