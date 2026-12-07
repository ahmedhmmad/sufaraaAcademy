'use client';

// برامج التحفيظ (spec/46، D128): تحفيظ وقراءة عربية وتثبيت وما تضيفه الإدارة، ولكل برنامج طريقة قياس.
// طريقة القياس تتغيّر بعد الإنشاء (D230): الأعمال السابقة تبقى بوحدتها، ويُعاد حساب التقدّم بالطريقة الجديدة.
import { useState } from 'react';
import { Badge, btnGhost, btnPrimary, Field, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

export interface HifzProgram { code: string; name: string; measure: 'quran' | 'book' | 'pages'; book_title: string | null; book_pages: number | null; active: boolean; has_exam: boolean; exam_pass_mark: number }
export const MEASURE: Record<HifzProgram['measure'], string> = { quran: 'بالقرآن حفظاً ومراجعة (من سورة/آية إلى سورة/آية)', book: 'بكتاب (من صفحة إلى صفحة)', pages: 'بالقرآن تثبيتاً (من سورة/آية إلى سورة/آية، فرع مستقل لا يُحسب حفظاً ولا مراجعة)' };

function Editor({ p, onDone }: { p: HifzProgram | null; onDone: () => void }) {
  const { busy, error, ready, run } = useAction();
  const [name, setName] = useState(p?.name ?? '');
  const [measure, setMeasure] = useState<HifzProgram['measure']>(p?.measure ?? 'quran');
  const [title, setTitle] = useState(p?.book_title ?? '');
  const [pages, setPages] = useState(p?.book_pages ? String(p.book_pages) : '');
  const changed = !!p && measure !== p.measure;
  const ok = name.trim().length >= 2 && (measure !== 'book' || (title.trim().length >= 2 && Number(pages) >= 1));
  return (
    <div className="space-y-3 rounded-xl border border-gold bg-gold-soft p-4">
      <div className="grid gap-3 sm:grid-cols-2">
        <Field label="اسم البرنامج" htmlFor="hp-n"><input id="hp-n" value={name} onChange={(e) => setName(e.target.value)} className={inputCls} placeholder="مثل: تلقين" /></Field>
        <Field label="طريقة القياس" htmlFor="hp-m" hint={changed ? 'الأعمال المسجّلة سابقاً تبقى كما سُجّلت، والتسجيل من الآن بالطريقة الجديدة، ويُعاد حساب تقدّم الطلاب بها' : undefined}>
          <select id="hp-m" value={measure} onChange={(e) => setMeasure(e.target.value as HifzProgram['measure'])} className={inputCls}>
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
          onClick={() => {
            if (changed && !window.confirm(`تغيير طريقة قياس «${p!.name}» من «${MEASURE[p!.measure]}» إلى «${MEASURE[measure]}»؟
الأعمال السابقة تبقى كما سُجّلت، والتسجيل من الآن بالطريقة الجديدة.`)) return;
            void run(() => rpc('save_hifz_program', { p_code: p?.code ?? null, p_name: name, p_measure: measure, p_book_title: measure === 'book' ? title : null, p_book_pages: measure === 'book' ? Number(pages) : null, p_active: p?.active ?? true }), { success: 'حُفظ البرنامج', onOk: onDone });
          }}>
          حفظ
        </button>
        <button type="button" className={btnGhost} onClick={onDone}>إلغاء</button>
      </div>
      {error ? <Notice kind="error">{error}</Notice> : null}
    </div>
  );
}

/** «له اختبار نهائي» ودرجة نجاحه (spec/105): يرصده المعلم من صفحة الطالب، والنجاح ينقله إلى برنامج آخر */
function ExamToggle({ p }: { p: HifzProgram }) {
  const { busy, error, ready, run } = useAction();
  const [mark, setMark] = useState(String(p.exam_pass_mark));
  return (
    <span className="flex flex-wrap items-center gap-2">
      <label className="inline-flex items-center gap-1 text-xs font-bold text-gold-700">
        <input type="checkbox" checked={p.has_exam} disabled={busy || !ready}
          onChange={(e) => run(() => rpc('set_program_exam', { p_code: p.code, p_has_exam: e.target.checked, p_pass_mark: Number(mark) }))} />
        له اختبار نهائي
      </label>
      {p.has_exam ? (
        <label className="inline-flex items-center gap-1 text-xs font-bold text-gold-700">
          النجاح من :
          <input value={mark} onChange={(e) => setMark(e.target.value)} inputMode="decimal" dir="ltr" aria-label={`درجة نجاح ${p.name}`} className={`${inputCls} h-9 w-16 py-0 text-center`}
            onBlur={() => { if (Number(mark) !== p.exam_pass_mark) void run(() => rpc('set_program_exam', { p_code: p.code, p_has_exam: true, p_pass_mark: Number(mark) })); }} />
        </label>
      ) : null}
      {error ? <span className="text-xs text-bad-fg">{error}</span> : null}
    </span>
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
              {p.has_exam ? <> <Badge tone="gold">اختبار نهائي · النجاح من {p.exam_pass_mark}</Badge></> : null}
            </span>
            <span className="flex gap-2">
              <ExamToggle p={p} />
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
