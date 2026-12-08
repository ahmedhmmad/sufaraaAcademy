'use client';

// برامج التحفيظ (spec/46، D128): تحفيظ وقراءة عربية وتثبيت وما تضيفه الإدارة، ولكل برنامج طريقة قياس.
// طريقة القياس تتغيّر بعد الإنشاء (D230): الأعمال السابقة تبقى بوحدتها، ويُعاد حساب التقدّم بالطريقة الجديدة.
import { useState } from 'react';
import { Badge, btnGhost, btnPrimary, Field, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';
import { GradeBandsEditor } from '@/components/GradeBandsEditor';
import { DEFAULT_BANDS, gradeBandsError, normalizeBands, type GradeBand } from '@/lib/grade-bands';

export interface HifzProgram {
  code: string; name: string; measure: 'quran' | 'book' | 'pages'; book_title: string | null; book_pages: number | null; active: boolean;
  has_exam: boolean; exam_pass_mark: number; exam_template_id: string | null;
  exam_template: { criteria: { pass_mark?: number } | null; grade_bands: GradeBand[] | null } | null;
}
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

/**
 * «قالب الاختبار» للبرنامج (spec/107): درجة النجاح والتقديرات، ومنه تُحسب تقديرات اختبار اللجنة.
 * الحفظ ينشئ إصداراً جديداً من القالب 'program:<code>'، والإزالة تُلغي اختبار البرنامج.
 */
function ExamTemplateEditor({ p, onDone }: { p: HifzProgram; onDone: () => void }) {
  const { busy, error, ready, run } = useAction();
  const [passMark, setPassMark] = useState<number>(p.exam_template?.criteria?.pass_mark ?? p.exam_pass_mark ?? 60);
  const [bands, setBands] = useState<GradeBand[]>(p.exam_template?.grade_bands?.length ? p.exam_template.grade_bands : DEFAULT_BANDS);
  const invalid = gradeBandsError(bands, passMark);
  return (
    <div className="mt-2 w-full space-y-3 rounded-xl border border-gold bg-gold-soft p-4">
      <p className="text-sm font-extrabold text-navy">قالب اختبار {p.name}</p>
      <Field label="درجة النجاح (من 100)" htmlFor={`pm-${p.code}`}>
        <input id={`pm-${p.code}`} inputMode="decimal" dir="ltr" value={passMark} onChange={(e) => setPassMark(e.target.value as unknown as number)} className={`${inputCls} w-24 text-left`} />
      </Field>
      <GradeBandsEditor bands={bands} onChange={setBands} />
      {invalid ? <Notice kind="error">{invalid}</Notice> : null}
      <div className="flex flex-wrap gap-2">
        <button type="button" className={btnPrimary} disabled={busy || !ready || !!invalid}
          onClick={() => run(() => rpc('set_program_exam_template', { p_code: p.code, p_pass_mark: Number(passMark), p_grade_bands: normalizeBands(bands) }), { success: 'حُفظ قالب الاختبار', onOk: onDone })}>
          حفظ القالب
        </button>
        {p.exam_template_id ? (
          <button type="button" className={btnGhost} disabled={busy || !ready}
            onClick={() => {
              if (!window.confirm(`إزالة اختبار «${p.name}»؟ لا تُنشأ له اختبارات لجنة جديدة بعدها.`)) return;
              void run(() => rpc('set_program_exam_template', { p_code: p.code, p_pass_mark: null, p_grade_bands: null }), { success: 'أُزيل اختبار البرنامج', onOk: onDone });
            }}>
            إزالة الاختبار
          </button>
        ) : null}
        <button type="button" className={btnGhost} onClick={onDone}>إلغاء</button>
      </div>
      {error ? <Notice kind="error">{error}</Notice> : null}
    </div>
  );
}

export function HifzProgramsForm({ programs }: { programs: HifzProgram[] }) {
  const { busy, error, ready, run } = useAction();
  const [editing, setEditing] = useState<HifzProgram | 'new' | null>(null);
  const [examFor, setExamFor] = useState<string | null>(null);
  return (
    <div className="space-y-3">
      <ul className="divide-y divide-line rounded-xl border border-line text-sm">
        {programs.map((p) => (
          <li key={p.code} className="flex flex-wrap items-center justify-between gap-2 px-3 py-2">
            <span>
              <b className={p.active ? 'text-navy' : 'text-ink-muted line-through'}>{p.name}</b>
              <span className="text-ink-muted"> · {MEASURE[p.measure]}{p.measure === 'book' ? ` · «${p.book_title}» ${p.book_pages} صفحة` : ''}</span>
              {!p.active ? <Badge tone="gray">متوقف</Badge> : null}
              {p.exam_template_id ? <> <Badge tone="gold">قالب الاختبار · النجاح من {p.exam_template?.criteria?.pass_mark ?? p.exam_pass_mark}</Badge></> : null}
            </span>
            <span className="flex gap-2">
              <button type="button" className={btnGhost} onClick={() => setExamFor(examFor === p.code ? null : p.code)}>قالب الاختبار</button>
              <button type="button" className={btnGhost} onClick={() => setEditing(p)}>تعديل</button>
              <button type="button" className={btnGhost} disabled={busy || !ready}
                onClick={() => run(() => rpc('save_hifz_program', { p_code: p.code, p_name: p.name, p_measure: p.measure, p_book_title: p.book_title, p_book_pages: p.book_pages, p_active: !p.active }))}>
                {p.active ? 'إيقاف' : 'تفعيل'}
              </button>
            </span>
            {examFor === p.code ? <ExamTemplateEditor p={p} onDone={() => setExamFor(null)} /> : null}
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
