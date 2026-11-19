'use client';

// برامج التحفيظ (spec/46، D128): تحفيظ وقراءة عربية وتثبيت وما تضيفه الإدارة، ولكل برنامج طريقة قياس.
// طريقة القياس لا تتغيّر بعد الإنشاء لأن الأعمال المسجّلة تعتمد عليها.
import { useState } from 'react';
import { Badge, btnGhost, btnPrimary, Field, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

export interface HifzProgram { code: string; name: string; measure: 'quran' | 'book' | 'pages'; book_title: string | null; book_pages: number | null; active: boolean }
export const MEASURE: Record<HifzProgram['measure'], string> = { quran: 'بالقرآن (من سورة/آية إلى سورة/آية)', book: 'بكتاب (من صفحة إلى صفحة)', pages: 'بصفحات حرة' };

function Editor({ p, onDone }: { p: HifzProgram | null; onDone: () => void }) {
  const { busy, error, ready, run } = useAction();
  const [name, setName] = useState(p?.name ?? '');
  const [measure, setMeasure] = useState<HifzProgram['measure']>(p?.measure ?? 'quran');
  const [title, setTitle] = useState(p?.book_title ?? '');
  const [pages, setPages] = useState(p?.book_pages ? String(p.book_pages) : '');
  const ok = name.trim().length >= 2 && (measure !== 'book' || (title.trim().length >= 2 && Number(pages) >= 1));
  return (
    <div className="space-y-3 rounded-xl border border-gold bg-gold-soft p-4">
      <div className="grid gap-3 sm:grid-cols-2">
        <Field label="اسم البرنامج" htmlFor="hp-n"><input id="hp-n" value={name} onChange={(e) => setName(e.target.value)} className={inputCls} placeholder="مثل: تلقين" /></Field>
        <Field label="طريقة القياس" htmlFor="hp-m" hint={p ? 'لا تتغيّر بعد الإنشاء' : undefined}>
          <select id="hp-m" value={measure} disabled={!!p} onChange={(e) => setMeasure(e.target.value as HifzProgram['measure'])} className={inputCls}>
            {(Object.keys(MEASURE) as HifzProgram['measure'][]).map((m) => <option key={m} value={m}>{MEASURE[m]}</option>)}
          </select>
        </Field>
        {measure === 'book' ? (
          <>
            <Field label="اسم الكتاب" htmlFor="hp-t"><input id="hp-t" value={title} onChange={(e) => setTitle(e.target.value)} className={inputCls} /></Field>
            <Field label="عدد صفحاته" htmlFor="hp-p"><input id="hp-p" dir="ltr" inputMode="numeric" value={pages} onChange={(e) => setPages(e.target.value.replace(/\D/g, ''))} className={`${inputCls} w-32`} /></Field>
          </>
        ) : null}
      </div>
      <div className="flex gap-2">
        <button type="button" className={btnPrimary} disabled={busy || !ready || !ok}
          onClick={() => run(() => rpc('save_hifz_program', { p_code: p?.code ?? null, p_name: name, p_measure: measure, p_book_title: measure === 'book' ? title : null, p_book_pages: measure === 'book' ? Number(pages) : null, p_active: p?.active ?? true }), { success: 'حُفظ البرنامج', onOk: onDone })}>
          حفظ
        </button>
        <button type="button" className={btnGhost} onClick={onDone}>إلغاء</button>
      </div>
      {error ? <Notice kind="error">{error}</Notice> : null}
    </div>
  );
}

export function HifzProgramsForm({ programs }: { programs: HifzProgram[] }) {
  const { busy, error, ready, run } = useAction();
  const [editing, setEditing] = useState<HifzProgram | 'new' | null>(null);
  return (
    <div className="space-y-3">
      <ul className="divide-y divide-line rounded-xl border border-line text-sm">
        {programs.map((p) => (
          <li key={p.code} className="flex flex-wrap items-center justify-between gap-2 px-3 py-2">
            <span>
              <b className={p.active ? 'text-navy' : 'text-ink-muted line-through'}>{p.name}</b>
              <span className="text-ink-muted"> · {MEASURE[p.measure]}{p.measure === 'book' ? ` · «${p.book_title}» ${p.book_pages} صفحة` : ''}</span>
              {!p.active ? <Badge tone="gray">متوقف</Badge> : null}
            </span>
            <span className="flex gap-2">
              <button type="button" className={btnGhost} onClick={() => setEditing(p)}>تعديل</button>
              <button type="button" className={btnGhost} disabled={busy || !ready}
                onClick={() => run(() => rpc('save_hifz_program', { p_code: p.code, p_name: p.name, p_measure: p.measure, p_book_title: p.book_title, p_book_pages: p.book_pages, p_active: !p.active }))}>
                {p.active ? 'إيقاف' : 'تفعيل'}
              </button>
            </span>
          </li>
        ))}
      </ul>
      {editing ? <Editor key={editing === 'new' ? 'new' : editing.code} p={editing === 'new' ? null : editing} onDone={() => setEditing(null)} />
        : <button type="button" className={btnGhost} onClick={() => setEditing('new')}>إضافة برنامج</button>}
      {error ? <Notice kind="error">{error}</Notice> : null}
      <p className="text-xs text-ink-muted">برامج الدورات هي دورات الكتالوج في «برامج الأكاديمية». البرنامج المتوقف يبقى لمن سُجّل فيه ولا يُختار جديداً.</p>
    </div>
  );
}
