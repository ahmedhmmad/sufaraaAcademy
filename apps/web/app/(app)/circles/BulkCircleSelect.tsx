'use client';

import Link from 'next/link';
import { createContext, useContext, useMemo, useState, type ReactNode } from 'react';
import { btnDanger, btnGhost, btnPrimary, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

/**
 * الحذف الجماعي للحلقات والدورات لمدير النظام (spec/95): اختيار عدة حلقات بمربعات الاختيار ثم إجراء واحد.
 * كل إجراء دفعة واحدة في قاعدة البيانات (كلها أو لا شيء) وبقواعد الإجراء المفرد نفسها (spec/94).
 */

interface Item {
  name: string;
  students: number;
  /** لها شهادة صادرة: تُستعاد ولا تُحذف نهائياً */
  noPurge?: boolean;
}

interface Ctx {
  items: Map<string, Item>;
  selected: Set<string>;
  toggle: (id: string) => void;
  setAll: (on: boolean) => void;
  clear: () => void;
}

const BulkCtx = createContext<Ctx | null>(null);

function useBulk() {
  const ctx = useContext(BulkCtx);
  if (!ctx) throw new Error('BulkCircleSelect: خارج المزوّد');
  return ctx;
}

/** يحيط بقائمة الحلقات؛ `items` ما يجوز اختياره بأسمائه وعدد طلابه */
export function BulkSelectProvider({ items, children }: { items: { id: string; name: string; students: number; noPurge?: boolean }[]; children: ReactNode }) {
  const map = useMemo(() => new Map(items.map((i) => [i.id, { name: i.name, students: i.students, noPurge: i.noPurge }])), [items]);
  const [selected, setSelected] = useState<Set<string>>(new Set());
  const value: Ctx = {
    items: map,
    selected,
    toggle: (id) =>
      setSelected((prev) => {
        const next = new Set(prev);
        if (next.has(id)) next.delete(id);
        else next.add(id);
        return next;
      }),
    setAll: (on) => setSelected(on ? new Set(map.keys()) : new Set()),
    clear: () => setSelected(new Set()),
  };
  return <BulkCtx.Provider value={value}>{children}</BulkCtx.Provider>;
}

/** مربع اختيار حلقة واحدة (لا يظهر لما لا يجوز اختياره) */
export function BulkCheck({ id, name }: { id: string; name: string }) {
  const { items, selected, toggle } = useBulk();
  if (!items.has(id)) return null;
  return (
    <input
      type="checkbox"
      className="h-5 w-5 shrink-0 cursor-pointer accent-navy"
      checked={selected.has(id)}
      onChange={() => toggle(id)}
      aria-label={`اختيار «${name}»`}
    />
  );
}

function SelectAll() {
  const { items, selected, setAll } = useBulk();
  const all = items.size > 0 && selected.size === items.size;
  return (
    <label className="inline-flex cursor-pointer items-center gap-2 text-sm font-bold text-navy">
      <input type="checkbox" className="h-5 w-5 accent-navy" checked={all} onChange={() => setAll(!all)} />
      تحديد الكل ({items.size})
    </label>
  );
}

function selectionSummary(items: Map<string, Item>, selected: Set<string>) {
  const ids = [...selected].filter((id) => items.has(id));
  const students = ids.reduce((n, id) => n + (items.get(id)?.students ?? 0), 0);
  const names = ids.map((id) => items.get(id)?.name ?? '');
  const locked = ids.filter((id) => items.get(id)?.noPurge).map((id) => items.get(id)?.name ?? '');
  return { ids, students, names, locked };
}

function Names({ names }: { names: string[] }) {
  const shown = names.slice(0, 8);
  return (
    <span className="text-navy">
      {shown.map((n) => `«${n}»`).join('، ')}
      {names.length > shown.length ? ` و${names.length - shown.length} غيرها` : ''}
    </span>
  );
}

/** شريط الحذف الناعم الجماعي: سبب واحد للجميع وكتابة «حذف» مرة واحدة */
export function BulkDeleteBar() {
  const { items, selected, clear } = useBulk();
  const { busy, error, done, ready, run, setDone } = useAction();
  const [reason, setReason] = useState('');
  const [typed, setTyped] = useState('');
  const { ids, students, names } = selectionSummary(items, selected);
  if (!items.size) return null;

  return (
    <div className="mb-4 rounded-xl border border-line bg-navy-50 p-3">
      <div className="flex flex-wrap items-center gap-3">
        <SelectAll />
        {ids.length ? (
          <span className="text-sm text-ink">
            اخترت <b className="tabular-nums">{ids.length}</b> للحذف
            {students ? <> وفيها <b className="tabular-nums">{students}</b> تسجيلاً نشطاً يُنهى</> : null}
          </span>
        ) : (
          <span className="text-sm text-ink-muted">اختر الحلقات أو الدورات التي أُنشئت خطأً لحذفها معاً (مدير النظام)</span>
        )}
        {ids.length ? (
          <button type="button" className={btnGhost} onClick={clear}>
            إلغاء الاختيار
          </button>
        ) : null}
      </div>
      {ids.length ? (
        <div className="mt-3 space-y-2 border-t border-line pt-3">
          <p className="text-sm">
            تُحذف: <Names names={names} />. تبقى سجلاتها محفوظة، وتظهر في{' '}
            <Link href="/circles/deleted" className="font-bold text-gold-700 underline">
              المحذوفات
            </Link>{' '}
            لتُستعاد أو تُحذف نهائياً. وما كان مربوطاً بشعبة في الركيزة يُفكّ ربطه، فتُنشئ المزامنة التالية بدله.
          </p>
          <div className="flex flex-wrap items-end gap-2">
            <label className="text-sm">
              <span className="mb-1 block font-bold text-gold-700">السبب :</span>
              <input value={reason} onChange={(e) => setReason(e.target.value)} maxLength={500} placeholder="مثلاً: أُنشئت مكررة" className={`${inputCls} min-w-64`} />
            </label>
            <label className="text-sm">
              <span className="mb-1 block font-bold text-bad-fg">اكتب «حذف» للتأكيد :</span>
              <input value={typed} onChange={(e) => setTyped(e.target.value)} className={`${inputCls} w-28`} />
            </label>
            <button
              type="button"
              className={btnDanger}
              disabled={busy || !ready || typed.trim() !== 'حذف' || reason.trim().length < 3}
              onClick={() =>
                run(() => rpc<{ deleted: number; ended_enrollments: number }>('soft_delete_circles', { p_circles: ids, p_reason: reason.trim() }), {
                  onOk: (r) => {
                    clear();
                    setReason('');
                    setTyped('');
                    setDone(`حُذفت ${r.deleted}، وأُنهي ${r.ended_enrollments} تسجيلاً. تجدها في «المحذوفات».`);
                  },
                })
              }
            >
              {busy ? '…' : `احذف ${ids.length}`}
            </button>
          </div>
        </div>
      ) : null}
      {error ? <div className="mt-2"><Notice kind="error">{error}</Notice></div> : null}
      {done ? <div className="mt-2"><Notice kind="success">{done}</Notice></div> : null}
    </div>
  );
}

/** شريط «المحذوفات»: استعادة المحدَّد أو حذفه نهائياً معاً (ما له شهادة صادرة لا يُختار) */
export function BulkDeletedBar() {
  const { items, selected, clear } = useBulk();
  const restore = useAction();
  const purge = useAction();
  const [confirm, setConfirm] = useState(false);
  const [typed, setTyped] = useState('');
  const { ids, names, locked } = selectionSummary(items, selected);
  if (!items.size) return null;

  return (
    <div className="rounded-xl border border-line bg-navy-50 p-3">
      <div className="flex flex-wrap items-center gap-3">
        <SelectAll />
        {ids.length ? (
          <>
            <span className="text-sm text-ink">
              اخترت <b className="tabular-nums">{ids.length}</b>
            </span>
            <button
              type="button"
              className={btnPrimary}
              disabled={restore.busy || !restore.ready}
              onClick={() =>
                restore.run(() => rpc<{ restored: number; restored_enrollments: number }>('restore_deleted_circles', { p_circles: ids }), {
                  onOk: (r) => {
                    clear();
                    restore.setDone(`استُعيدت ${r.restored} موقوفة في الأرشيف، بـ${r.restored_enrollments} تسجيلاً.`);
                  },
                })
              }
            >
              {restore.busy ? '…' : `استعادة ${ids.length}`}
            </button>
            {!confirm ? (
              <button type="button" className={btnDanger} disabled={locked.length > 0} onClick={() => setConfirm(true)}>
                حذف نهائي لـ{ids.length}
              </button>
            ) : null}
            <button
              type="button"
              className={btnGhost}
              onClick={() => {
                clear();
                setConfirm(false);
              }}
            >
              إلغاء الاختيار
            </button>
          </>
        ) : (
          <span className="text-sm text-ink-muted">
            اختر عدة حلقات لاستعادتها أو حذفها نهائياً معاً
          </span>
        )}
      </div>
      {locked.length ? (
        <p className="mt-2 text-sm text-ink">
          لا حذف نهائي للمحدَّد: لـ<Names names={locked} /> شهادة صادرة. أزلها من الاختيار للحذف النهائي، أو استعدها.
        </p>
      ) : null}
      {confirm && ids.length && !locked.length ? (
        <div className="mt-3 space-y-2 border-t border-line pt-3">
          <p className="text-sm font-bold text-bad-fg">
            حذف نهائي لا رجعة فيه، مع كل سجلاتها (حضور وأعمال واختبارات وتقارير): <Names names={names} />
          </p>
          <div className="flex flex-wrap items-center gap-2">
            <label htmlFor="bulk-purge" className="text-sm font-bold text-bad-fg">
              اكتب «حذف» للتأكيد :
            </label>
            <input id="bulk-purge" value={typed} onChange={(e) => setTyped(e.target.value)} className={`${inputCls} h-9 w-28`} />
            <button
              type="button"
              className={btnDanger}
              disabled={purge.busy || !purge.ready || typed.trim() !== 'حذف'}
              onClick={() =>
                purge.run(() => rpc<{ purged: number }>('purge_deleted_circles', { p_circles: ids }), {
                  onOk: (r) => {
                    clear();
                    setConfirm(false);
                    setTyped('');
                    purge.setDone(`حُذفت ${r.purged} نهائياً.`);
                  },
                })
              }
            >
              {purge.busy ? '…' : `احذف ${ids.length} نهائياً`}
            </button>
            <button type="button" className={btnGhost} onClick={() => setConfirm(false)}>
              تراجع
            </button>
          </div>
        </div>
      ) : null}
      {restore.error ? <div className="mt-2"><Notice kind="error">{restore.error}</Notice></div> : null}
      {restore.done ? <div className="mt-2"><Notice kind="success">{restore.done}</Notice></div> : null}
      {purge.error ? <div className="mt-2"><Notice kind="error">{purge.error}</Notice></div> : null}
      {purge.done ? <div className="mt-2"><Notice kind="success">{purge.done}</Notice></div> : null}
    </div>
  );
}
