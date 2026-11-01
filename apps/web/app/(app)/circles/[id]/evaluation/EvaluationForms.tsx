'use client';

import { useRouter } from 'next/navigation';
import { useState } from 'react';
import { btnDanger, btnGhost, btnPrimary, Field, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

export interface Assessment {
  id: string;
  title: string;
  weight: number;
  max_score: number;
}
export interface Band {
  min: number;
  label: string;
}
export interface Evaluation {
  course: {
    id: string;
    circle_id: string;
    title: string;
    pass_mark: number;
    grade_bands: Band[];
    results_status: 'open' | 'in_review' | 'approved';
    results_approved_at: string | null;
    results_note: string | null;
  };
  assessments: Assessment[];
  students: { id: string; name: string; grades: Record<string, number>; final_score: number | null; grade: string | null; passed: boolean | null }[];
  can: { manage: boolean; grade: boolean; reopen: boolean };
  reopen_log: { reason: string; at: string; actor: string | null }[];
}

/** مكوّنات التقييم: العنوان والوزن والدرجة العظمى (الأوزان 100 شرط للإرسال، والحفظ مسموح قبلها) */
export function AssessmentsEditor({ courseId, items, editable }: { courseId: string; items: Assessment[]; editable: boolean }) {
  const router = useRouter();
  const { busy, error, done, ready, run } = useAction();
  const [rows, setRows] = useState(items.length ? items.map((a) => ({ id: a.id, title: a.title, weight: String(a.weight), max: String(a.max_score) })) : [{ id: '', title: '', weight: '', max: '' }]);
  const set = (i: number, p: Partial<(typeof rows)[number]>) => setRows((r) => r.map((x, k) => (k === i ? { ...x, ...p } : x)));
  const total = rows.reduce((n, r) => n + (Number(r.weight) || 0), 0);
  if (!editable)
    return items.length ? (
      <ul className="flex flex-wrap gap-2 text-sm">
        {items.map((a) => (
          <li key={a.id} className="rounded-lg border border-line px-3 py-1.5">
            <b className="text-navy">{a.title}</b> <span className="text-ink-muted">الوزن {a.weight} · من {a.max_score}</span>
          </li>
        ))}
      </ul>
    ) : (
      <p className="text-sm text-ink-muted">لم تُحدَّد المكوّنات بعد.</p>
    );
  return (
    <div className="space-y-3">
      {rows.map((r, i) => (
        <div key={i} className="grid gap-2 sm:grid-cols-[1fr_7rem_7rem_auto]">
          <input value={r.title} onChange={(e) => set(i, { title: e.target.value })} placeholder="المكوّن (مثل: واجبات)" aria-label="المكوّن" className={inputCls} />
          <input value={r.weight} onChange={(e) => set(i, { weight: e.target.value })} inputMode="decimal" dir="ltr" placeholder="الوزن" aria-label="الوزن" className={inputCls} />
          <input value={r.max} onChange={(e) => set(i, { max: e.target.value })} inputMode="decimal" dir="ltr" placeholder="الدرجة العظمى" aria-label="الدرجة العظمى" className={inputCls} />
          <button type="button" className={btnGhost} disabled={rows.length === 1} onClick={() => setRows((x) => x.filter((_, k) => k !== i))}>
            حذف
          </button>
        </div>
      ))}
      <div className="flex flex-wrap items-center gap-2">
        <button type="button" className={btnGhost} disabled={rows.length >= 20} onClick={() => setRows((x) => [...x, { id: '', title: '', weight: '', max: '' }])}>
          إضافة مكوّن
        </button>
        <button
          type="button"
          className={btnPrimary}
          disabled={busy || !ready}
          onClick={() =>
            run(
              () =>
                rpc('set_course_assessments', {
                  p_course: courseId,
                  p_items: rows.filter((r) => r.title.trim()).map((r) => ({ id: r.id || null, title: r.title.trim(), weight: Number(r.weight), max_score: Number(r.max) })),
                }),
              { success: 'حُفظت المكوّنات', onOk: () => router.refresh() },
            )
          }
        >
          حفظ المكوّنات
        </button>
        <span className={`text-sm font-bold ${total === 100 ? 'text-ok-fg' : 'text-gold-700'}`}>المجموع {total}{total === 100 ? '' : ' (يجب أن يكون 100 قبل الإرسال للاعتماد)'}</span>
      </div>
      <p className="text-xs text-ink-muted">حذف مكوّن يحذف درجاته المرصودة.</p>
      {error ? <Notice kind="error">{error}</Notice> : done ? <Notice kind="success">{done}</Notice> : null}
    </div>
  );
}

/** شرائح التقدير الخاصة بالدورة (D90-2): الحد الأدنى والتسمية، وما دون أدناها «راسب» */
export function BandsEditor({ courseId, bands, editable }: { courseId: string; bands: Band[]; editable: boolean }) {
  const router = useRouter();
  const { busy, error, done, ready, run } = useAction();
  const sorted = [...bands].sort((a, b) => b.min - a.min);
  const [rows, setRows] = useState(sorted.map((b) => ({ min: String(b.min), label: b.label })));
  const set = (i: number, p: Partial<(typeof rows)[number]>) => setRows((r) => r.map((x, k) => (k === i ? { ...x, ...p } : x)));
  if (!editable)
    return (
      <p className="text-sm">
        {sorted.map((b) => `${b.label} ≥ ${b.min}`).join('، ')}، وما دون ذلك راسب.
      </p>
    );
  return (
    <div className="space-y-2">
      {rows.map((r, i) => (
        <div key={i} className="flex flex-wrap items-center gap-2">
          <input value={r.label} onChange={(e) => set(i, { label: e.target.value })} aria-label="التقدير" className={`${inputCls} max-w-[10rem]`} />
          <span className="text-sm text-ink-muted">من</span>
          <input value={r.min} onChange={(e) => set(i, { min: e.target.value })} inputMode="decimal" dir="ltr" aria-label={`الحد الأدنى لـ ${r.label}`} className={`${inputCls} w-24`} />
          <button type="button" className={btnGhost} disabled={rows.length === 1} onClick={() => setRows((x) => x.filter((_, k) => k !== i))}>
            حذف
          </button>
        </div>
      ))}
      <div className="flex flex-wrap items-center gap-2">
        <button type="button" className={btnGhost} disabled={rows.length >= 10} onClick={() => setRows((x) => [...x, { min: '', label: '' }])}>
          إضافة شريحة
        </button>
        <button
          type="button"
          className={btnPrimary}
          disabled={busy || !ready}
          onClick={() =>
            run(() => rpc('set_course_grade_bands', { p_course: courseId, p_bands: rows.filter((r) => r.label.trim()).map((r) => ({ min: Number(r.min), label: r.label.trim() })) }), {
              success: 'حُفظت الشرائح',
              onOk: () => router.refresh(),
            })
          }
        >
          حفظ الشرائح
        </button>
        <span className="text-xs text-ink-muted">ما دون أدنى شريحة «راسب».</span>
      </div>
      {error ? <Notice kind="error">{error}</Notice> : done ? <Notice kind="success">{done}</Notice> : null}
    </div>
  );
}

/** شبكة الرصد: طلاب × مكوّنات، والمجموع والتقدير من الخادم بعد الحفظ (لا حساب في المتصفح) */
export function GradesGrid({ ev }: { ev: Evaluation }) {
  const router = useRouter();
  const { busy, error, done, ready, run } = useAction();
  const editable = ev.can.grade;
  const [cells, setCells] = useState<Record<string, string>>(() => {
    const m: Record<string, string> = {};
    for (const s of ev.students) for (const a of ev.assessments) m[`${s.id}|${a.id}`] = s.grades[a.id] === undefined ? '' : String(s.grades[a.id]);
    return m;
  });
  const [dirty, setDirty] = useState<Set<string>>(new Set());
  const change = (k: string, v: string) => {
    setCells((c) => ({ ...c, [k]: v }));
    setDirty((d) => new Set(d).add(k));
  };
  const save = () =>
    run(
      () =>
        rpc('submit_course_grades', {
          p_course: ev.course.id,
          p_items: [...dirty].map((k) => {
            const [student_id, assessment_id] = k.split('|');
            const v = cells[k]!.trim();
            return { student_id, assessment_id, score: v === '' ? null : Number(v) };
          }),
        }),
      {
        success: 'حُفظت الدرجات',
        onOk: () => {
          setDirty(new Set());
          router.refresh();
        },
      },
    );

  return (
    <div className="space-y-3">
      <div className="overflow-x-auto rounded-xl border border-line">
        <table className="w-full min-w-[36rem] border-collapse text-sm">
          <thead className="bg-gold text-navy">
            <tr>
              <th className="px-3 py-2.5 text-right text-xs font-extrabold">الطالب</th>
              {ev.assessments.map((a) => (
                <th key={a.id} className="whitespace-nowrap px-3 py-2.5 text-center text-xs font-extrabold">
                  {a.title}
                  <span className="block font-normal">من {a.max_score} · وزن {a.weight}</span>
                </th>
              ))}
              <th className="px-3 py-2.5 text-center text-xs font-extrabold">المجموع</th>
              <th className="px-3 py-2.5 text-center text-xs font-extrabold">التقدير</th>
            </tr>
          </thead>
          <tbody className="divide-y divide-line-soft">
            {ev.students.map((s, i) => (
              <tr key={s.id} className={i % 2 ? 'bg-navy-50/60' : ''}>
                <td className="px-3 py-2 font-bold text-navy">{s.name}</td>
                {ev.assessments.map((a) => {
                  const k = `${s.id}|${a.id}`;
                  return (
                    <td key={a.id} className="px-2 py-1.5 text-center">
                      {editable ? (
                        <input
                          value={cells[k] ?? ''}
                          onChange={(e) => change(k, e.target.value)}
                          inputMode="decimal"
                          dir="ltr"
                          aria-label={`${a.title} لـ ${s.name}`}
                          className={`${inputCls} w-20 text-center ${cells[k] === '' ? 'border-gold' : ''}`}
                        />
                      ) : (
                        <span className="tabular-nums">{cells[k] || '—'}</span>
                      )}
                    </td>
                  );
                })}
                <td className="px-3 py-2 text-center font-bold tabular-nums">{s.final_score ?? '—'}</td>
                <td className="px-3 py-2 text-center">{s.grade ? <span className={s.passed ? 'text-ok-fg' : 'text-bad-fg'}>{s.grade}</span> : '—'}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      {ev.students.length === 0 ? <p className="text-sm text-ink-muted">لا طلاب مسجَّلون في الدورة.</p> : null}
      {editable ? (
        <div className="flex flex-wrap items-center gap-2">
          <button type="button" className={btnPrimary} disabled={busy || !ready || dirty.size === 0} onClick={() => void save()}>
            {busy ? 'جارٍ الحفظ…' : `حفظ الدرجات${dirty.size ? ` (${dirty.size})` : ''}`}
          </button>
          <span className="text-xs text-ink-muted">الخانة الفارغة تمنع الإرسال للاعتماد؛ للغائب اكتب 0. المجموع والتقدير يحسبهما الخادم بعد الحفظ.</span>
        </div>
      ) : null}
      {error ? <Notice kind="error">{error}</Notice> : done ? <Notice kind="success">{done}</Notice> : null}
    </div>
  );
}

export function SubmitButton({ courseId, ready: complete }: { courseId: string; ready: boolean }) {
  const { busy, error, ready, run } = useAction();
  return (
    <div className="space-y-2">
      <button type="button" className={btnPrimary} disabled={busy || !ready} onClick={() => run(() => rpc('submit_course_results', { p_course: courseId }))}>
        إرسال النتائج للاعتماد
      </button>
      {!complete ? <p className="text-xs text-gold-700">يلزم قبل الإرسال: مجموع أوزان 100، ودرجة لكل طالب في كل مكوّن.</p> : null}
      {error ? <Notice kind="error">{error}</Notice> : null}
    </div>
  );
}

/** قرار المعتمِد على نتائج الدورة: اعتماد، أو إعادة للخطوة السابقة، أو إعادة للرصد، أو رفض (بملاحظة) */
export function ApprovalPanel({ instance, step, version, final, hasPrev }: { instance: string; step: number; version: number; final: boolean; hasPrev: boolean }) {
  const { busy, error, ready, run, setError } = useAction();
  const [note, setNote] = useState('');
  const act = (action: 'approve' | 'return' | 'return_prev' | 'reject') => {
    if (action !== 'approve' && note.trim().length < 3) {
      setError('اكتب ملاحظة القرار (3 أحرف فأكثر)');
      return;
    }
    void run(() => rpc('act_on_approval', { p_instance: instance, p_step_no: step, p_expected_version: version, p_action: action, p_comment: note }));
  };
  return (
    <div className="space-y-3">
      <Field label="ملاحظة القرار" htmlFor="ce-note" hint="إلزامية عند الإعادة أو الرفض">
        <input id="ce-note" value={note} onChange={(e) => setNote(e.target.value)} maxLength={2000} className={`${inputCls} w-full`} />
      </Field>
      <div className="flex flex-wrap gap-2">
        <button type="button" className={btnPrimary} disabled={busy || !ready} onClick={() => act('approve')}>
          {final ? 'اعتماد النتائج نهائياً' : 'اعتماد وإحالة للخطوة التالية'}
        </button>
        {hasPrev ? (
          <button type="button" className={btnGhost} disabled={busy || !ready} onClick={() => act('return_prev')}>
            إعادة للخطوة السابقة
          </button>
        ) : null}
        <button type="button" className={btnGhost} disabled={busy || !ready} onClick={() => act('return')}>
          إعادة للرصد
        </button>
        <button type="button" className={btnDanger} disabled={busy || !ready} onClick={() => act('reject')}>
          رفض
        </button>
      </div>
      {error ? <Notice kind="error">{error}</Notice> : null}
    </div>
  );
}

export function ReopenButton({ courseId }: { courseId: string }) {
  const { busy, error, ready, run, setError } = useAction();
  const [reason, setReason] = useState('');
  return (
    <div className="space-y-2">
      <Field label="سبب إعادة الفتح" htmlFor="ce-reason" hint="يُسجَّل، وتختفي النتيجة عن الطلاب حتى إعادة الاعتماد">
        <input id="ce-reason" value={reason} onChange={(e) => setReason(e.target.value)} maxLength={2000} className={`${inputCls} w-full`} />
      </Field>
      <button
        type="button"
        className={btnDanger}
        disabled={busy || !ready}
        onClick={() => (reason.trim().length < 3 ? setError('اكتب السبب') : void run(() => rpc('reopen_course_results', { p_course: courseId, p_reason: reason })))}
      >
        إعادة فتح الرصد
      </button>
      {error ? <Notice kind="error">{error}</Notice> : null}
    </div>
  );
}
