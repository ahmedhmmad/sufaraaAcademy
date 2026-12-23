'use client';

import { useState, type FormEvent } from 'react';
import { Badge, btnPrimary, Empty, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { hasPenalties, liveResult, type ScoringCriteria } from '@/lib/course-exam-items';
import type { GradeBand } from '@/lib/grade-bands';
import { gradeFromBands, parseMark, submissionSummary } from '@/lib/program-exam';
import { useAction } from '@/lib/use-action';

export interface Snapshot {
  criteria: ScoringCriteria;
  grade_bands?: GradeBand[];
  /** نتائج من كشف ورقي (spec/117): التقدير تقدير اللجنة كما كُتب، لا حساب */
  paper?: boolean;
  /** اختبار دورة بدرجة من 100 أو بنود (spec/120) */
  scheme?: 'full' | 'items';
}
interface Result {
  scores: Record<string, number>;
  mistakes: number;
  hesitations: number;
  notes: string | null;
  /** فارغة في الكشف الورقي بلا درجة (spec/117) */
  total: number | null;
  grade: string;
  passed: boolean;
  version: number;
}
export interface SheetRow {
  student_id: string;
  name: string;
  result: Result | null;
}

interface Draft {
  scores: Record<string, string>;
  mistakes: string;
  hesitations: string;
  notes: string;
  dirty: boolean;
}

function toDraft(r: Result | null): Draft {
  return {
    scores: Object.fromEntries(Object.entries(r?.scores ?? {}).map(([k, v]) => [k, String(v)])),
    mistakes: String(r?.mistakes ?? 0),
    hesitations: String(r?.hesitations ?? 0),
    notes: r?.notes ?? '',
    dirty: false,
  };
}

/** شاشة الرصد: جدول (مختبَر × بند). تُرسل الصفوف المعدَّلة دفعة واحدة، ويحسب الخادم المجموع والتقدير ويعيدهما. */
export function ScoringSheet({ examId, status, snapshot, rows }: { examId: string; status: string; snapshot: Snapshot; rows: SheetRow[] }) {
  const editable = status === 'scoring';
  const paper = !!snapshot.paper && !editable;
  const penalties = hasPenalties(snapshot.criteria) && !paper;
  // الكشف الورقي: تُعرض البنود التي وردت فيه وحدها
  const items = snapshot.criteria.items.filter((it) => !paper || rows.some((r) => r.result?.scores?.[it.key] !== undefined));
  const showTotal = !paper || rows.some((r) => r.result && r.result.total !== null);
  const [drafts, setDrafts] = useState<Record<string, Draft>>(() => Object.fromEntries(rows.map((r) => [r.student_id, toDraft(r.result)])));
  const [localError, setLocalError] = useState<string | null>(null);
  const { busy, error, done, ready, run } = useAction();

  const patch = (sid: string, p: Partial<Draft>) => setDrafts((d) => ({ ...d, [sid]: { ...d[sid]!, ...p, dirty: true } }));
  const setScore = (sid: string, key: string, v: string) => setDrafts((d) => ({ ...d, [sid]: { ...d[sid]!, scores: { ...d[sid]!.scores, [key]: v }, dirty: true } }));

  async function onSave(e: FormEvent) {
    e.preventDefault();
    setLocalError(null);
    const payload: Record<string, unknown>[] = [];
    for (const r of rows) {
      const d = drafts[r.student_id]!;
      if (!d.dirty) continue;
      const scores: Record<string, number> = {};
      for (const it of items) {
        const n = parseMark(d.scores[it.key] ?? '');
        if (n === null) return setLocalError(`أكمل درجات كل البنود للطالب «${r.name}» (أرقام فقط)`);
        if (n > it.max) return setLocalError(`درجة «${it.label}» للطالب «${r.name}» أكبر من ${it.max}`);
        scores[it.key] = n;
      }
      payload.push({
        student_id: r.student_id,
        scores,
        mistakes: Number(d.mistakes) || 0,
        hesitations: Number(d.hesitations) || 0,
        notes: d.notes || null,
        client_op_id: crypto.randomUUID(),
        ...(r.result ? { base_version: r.result.version } : {}),
      });
    }
    if (!payload.length) return setLocalError('لا تعديلات للحفظ');
    await run(() => rpc('submit_exam_scores', { p_exam: examId, p_items: payload }), { success: `حُفظت نتائج ${payload.length} مختبَر، وحسبها الخادم` });
  }

  if (!rows.length) return <Empty>لا مختبَرون.</Empty>;

  return (
    <form method="post" onSubmit={onSave} className="space-y-3">
      {!editable ? <Notice>{status === 'draft' || status === 'scheduled' ? 'يبدأ الرصد بعد الانتقال إلى «قيد الرصد».' : 'الرصد مغلق في هذه الحالة.'}</Notice> : null}
      <div className="overflow-x-auto rounded-lg border border-line">
        <table className="w-full min-w-[40rem] border-collapse text-sm">
          <thead className="bg-gold text-navy-900">
            <tr>
              <th className="px-3 py-2 text-right font-medium">المختبَر</th>
              {items.map((it) => (
                <th key={it.key} className="px-2 py-2 text-right font-medium">
                  {it.label} <span className="text-xs">/ {it.max}</span>
                </th>
              ))}
              {penalties ? (
                <>
                  <th className="px-2 py-2 text-right font-medium">أخطاء</th>
                  <th className="px-2 py-2 text-right font-medium">تنبيهات</th>
                </>
              ) : null}
              {showTotal ? <th className="px-3 py-2 text-right font-medium">المجموع <span className="text-xs">/ 100</span></th> : null}
              <th className="px-3 py-2 text-right font-medium">{paper ? 'تقدير اللجنة النهائي' : 'التقدير والنتيجة'}</th>
            </tr>
          </thead>
          <tbody className="divide-y divide-line-soft">
            {rows.map((r) => {
              const d = drafts[r.student_id]!;
              // أثناء التعديل معاينة فورية، وبعد الحفظ نتيجة الخادم
              const shown = d.dirty ? liveResult(snapshot.criteria, snapshot.grade_bands ?? [], d.scores, Number(d.mistakes) || 0, Number(d.hesitations) || 0) : r.result;
              return (
                <tr key={r.student_id} className="odd:bg-navy-50">
                  <td className="px-3 py-2 font-medium">{r.name}</td>
                  {items.map((it) => (
                    <td key={it.key} className="px-2 py-2">
                      <input
                        aria-label={`${it.label} — ${r.name}`}
                        inputMode="decimal"
                        dir="ltr"
                        disabled={!editable}
                        value={d.scores[it.key] ?? ''}
                        onChange={(e) => setScore(r.student_id, it.key, e.target.value)}
                        className={`${inputCls} w-20 text-left`}
                      />
                    </td>
                  ))}
                  {penalties ? (
                    <>
                      <td className="px-2 py-2">
                        <input aria-label={`أخطاء — ${r.name}`} inputMode="numeric" dir="ltr" disabled={!editable} value={d.mistakes} onChange={(e) => patch(r.student_id, { mistakes: e.target.value })} className={`${inputCls} w-16 text-left`} />
                      </td>
                      <td className="px-2 py-2">
                        <input aria-label={`تنبيهات — ${r.name}`} inputMode="numeric" dir="ltr" disabled={!editable} value={d.hesitations} onChange={(e) => patch(r.student_id, { hesitations: e.target.value })} className={`${inputCls} w-16 text-left`} />
                      </td>
                    </>
                  ) : null}
                  {showTotal ? <td className="px-3 py-2 font-bold tabular-nums text-navy">{shown?.total ?? '—'}</td> : null}
                  <td className="px-3 py-2">
                    {shown ? (
                      <span className="whitespace-nowrap">
                        {shown.grade} <Badge tone={shown.passed ? 'green' : 'red'}>{shown.passed ? 'ناجح' : 'راسب'}</Badge>
                      </span>
                    ) : (
                      <span className="text-ink-muted">{d.dirty ? 'أكمل البنود' : 'لم يُرصد'}</span>
                    )}
                    {d.dirty ? <span className="ms-1 text-xs text-ink-muted">(غير محفوظ)</span> : null}
                  </td>
                </tr>
              );
            })}
          </tbody>
        </table>
      </div>
      {paper ? (
        <p className="text-xs text-ink-muted">من كشف ورقي: التقدير كما كتبته اللجنة، والمعروض من الدرجات ما ورد في الكشف وحده؛ وما لم يرد فيه غير مسجّل في النظام.</p>
      ) : (
        <p className="text-xs text-ink-muted">
          درجة النجاح {snapshot.criteria.pass_mark}.{' '}
          {penalties ? `يُخصم ${snapshot.criteria.penalties?.mistake ?? 0} عن كل خطأ و${snapshot.criteria.penalties?.hesitation ?? 0} عن كل تنبيه. ` : ''}
          المجموع والتقدير يُحسبان تلقائياً، ويثبّتهما الخادم عند الحفظ.
        </p>
      )}
      {editable ? (
        <div className="flex flex-wrap items-center gap-3">
          <button type="submit" className={btnPrimary} disabled={busy || !ready}>
            {busy ? 'جارٍ الحفظ…' : 'حفظ الدرجات'}
          </button>
          {localError ? <Notice kind="error">{localError}</Notice> : null}
          {error ? <Notice kind="error">{error}</Notice> : null}
          {done ? <Notice kind="success">{done}</Notice> : null}
        </div>
      ) : null}
    </form>
  );
}

/** درجة واحدة لكل مختبَر (من 100) في اختبار البرنامج؛ التقدير يظهر فوراً من حدود لقطة القالب، والخادم هو المرجع عند الحفظ. */
export function ProgramScoringSheet({
  examId,
  status,
  version,
  snapshot,
  rows,
  nextProgram,
}: {
  examId: string;
  status: string;
  version: number;
  snapshot: Snapshot;
  rows: SheetRow[];
  /** اسم البرنامج التالي لكل طالب */
  nextProgram: Record<string, string>;
}) {
  const editable = status === 'scoring';
  const passMark = snapshot.criteria.pass_mark;
  const bands = snapshot.grade_bands ?? [];
  const [drafts, setDrafts] = useState<Record<string, { mark: string; dirty: boolean }>>(() =>
    Object.fromEntries(rows.map((r) => [r.student_id, { mark: r.result ? String(r.result.total ?? '') : '', dirty: false }])),
  );
  const [localError, setLocalError] = useState<string | null>(null);
  const [confirming, setConfirming] = useState(false);
  const save = useAction();
  const send = useAction();

  const dirtyCount = Object.values(drafts).filter((d) => d.dirty).length;
  const live = (sid: string) => {
    const n = parseMark(drafts[sid]?.mark ?? '');
    return n === null ? null : gradeFromBands(n, bands, passMark);
  };
  const summary = submissionSummary(rows);

  async function onSave(e: FormEvent) {
    e.preventDefault();
    setLocalError(null);
    const payload: Record<string, unknown>[] = [];
    for (const r of rows) {
      const d = drafts[r.student_id]!;
      if (!d.dirty) continue;
      const n = parseMark(d.mark);
      if (n === null) return setLocalError(`درجة الطالب «${r.name}» رقم من 0 إلى 100`);
      payload.push({
        student_id: r.student_id,
        scores: { mark: n },
        mistakes: 0,
        hesitations: 0,
        client_op_id: crypto.randomUUID(),
        ...(r.result ? { base_version: r.result.version } : {}),
      });
    }
    if (!payload.length) return setLocalError('لا تعديلات للحفظ');
    await save.run(() => rpc('submit_exam_scores', { p_exam: examId, p_items: payload }), { success: `حُفظت درجات ${payload.length} مختبَر` });
  }

  async function onSend() {
    await send.run(() => rpc('submit_program_exam', { p_exam: examId, p_expected_version: version }));
  }

  if (!rows.length) return <Empty>لا مختبَرون.</Empty>;

  return (
    <div className="space-y-3">
      {!editable ? <Notice>{status === 'scored' ? 'أُرسل الكشف وينتظر اعتماد مشرف المركز.' : 'الرصد مغلق في هذه الحالة.'}</Notice> : null}
      <form method="post" onSubmit={onSave} className="space-y-3">
        <div className="overflow-x-auto rounded-lg border border-line">
          <table className="w-full min-w-[36rem] border-collapse text-sm">
            <thead className="bg-gold text-navy-900">
              <tr>
                <th className="px-3 py-2 text-right font-bold">المختبَر</th>
                <th className="px-2 py-2 text-right font-bold">البرنامج التالي</th>
                <th className="px-2 py-2 text-right font-bold">
                  الدرجة <span className="text-xs">/ 100</span>
                </th>
                <th className="px-3 py-2 text-right font-bold">التقدير والنتيجة</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-line">
              {rows.map((r) => {
                const d = drafts[r.student_id]!;
                const g = live(r.student_id);
                return (
                  <tr key={r.student_id} className="odd:bg-navy-50">
                    <td className="px-3 py-2 font-medium text-navy">{r.name}</td>
                    <td className="px-2 py-2">{nextProgram[r.student_id] ?? '—'}</td>
                    <td className="px-2 py-2">
                      <input
                        aria-label={`الدرجة — ${r.name}`}
                        inputMode="decimal"
                        dir="ltr"
                        disabled={!editable}
                        value={d.mark}
                        onChange={(e) => setDrafts((x) => ({ ...x, [r.student_id]: { mark: e.target.value, dirty: true } }))}
                        className={`${inputCls} w-24 text-left`}
                      />
                    </td>
                    <td className="px-3 py-2">
                      {g ? (
                        <span className="whitespace-nowrap">
                          {g.grade} <Badge tone={g.passed ? 'green' : 'red'}>{g.passed ? 'ناجح' : 'راسب'}</Badge>
                          {d.dirty ? <span className="ms-1 text-xs text-ink-muted">(غير محفوظ)</span> : null}
                        </span>
                      ) : (
                        <span className="text-ink-muted">لم يُرصد</span>
                      )}
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
        <p className="text-xs text-ink-muted">درجة النجاح {passMark}. التقدير من قالب البرنامج، ويعتمد الخادم الحساب عند الحفظ.</p>
        {editable ? (
          <div className="flex flex-wrap items-center gap-3">
            <button type="submit" className={btnPrimary} disabled={save.busy || !save.ready}>
              {save.busy ? 'جارٍ الحفظ…' : 'حفظ الدرجات'}
            </button>
            {localError ? <Notice kind="error">{localError}</Notice> : null}
            {save.error ? <Notice kind="error">{save.error}</Notice> : null}
            {save.done ? <Notice kind="success">{save.done}</Notice> : null}
          </div>
        ) : null}
      </form>

      {editable ? (
        <div className="space-y-3 border-t border-line pt-4">
          {!confirming ? (
            <div className="flex flex-wrap items-center gap-3">
              <button
                type="button"
                className={btnPrimary}
                disabled={dirtyCount > 0 || summary.missing.length > 0}
                onClick={() => setConfirming(true)}
              >
                إرسال الكشف
              </button>
              <span className="text-xs text-ink-muted">
                {dirtyCount > 0 ? 'احفظ الدرجات أولاً.' : summary.missing.length ? `بقي ${summary.missing.length} بلا درجة.` : 'يُرسل الناجحون كقائمة واحدة إلى مشرف المركز.'}
              </span>
            </div>
          ) : (
            <div className="space-y-3 rounded-lg border border-gold bg-gold-soft p-4 text-sm">
              <p className="font-bold text-navy">تأكيد إرسال الكشف (لا رجوع بعد الإرسال)</p>
              <p>
                <span className="font-bold text-gold-700">الناجحون ({summary.passed.length}) : </span>
                <span className="text-navy">{summary.passed.join('، ') || '—'}</span>
              </p>
              <p>
                <span className="font-bold text-gold-700">الراسبون ({summary.failed.length}) : </span>
                <span className="text-navy">{summary.failed.join('، ') || '—'}</span>
              </p>
              <p className="text-xs text-ink-muted">
                {summary.passed.length ? 'يُرسل الناجحون إلى مشرف المركز للاعتماد، ويبقى الراسبون في برنامجهم ويمكنهم اختباراً جديداً.' : 'لا ناجح: يُعتمد الاختبار فوراً وتظهر الدرجات للطلاب.'}
              </p>
              <div className="flex flex-wrap items-center gap-3">
                <button type="button" className={btnPrimary} disabled={send.busy || !send.ready} onClick={onSend}>
                  {send.busy ? 'جارٍ الإرسال…' : 'تأكيد الإرسال'}
                </button>
                <button type="button" className="text-sm text-navy hover:underline" onClick={() => setConfirming(false)}>
                  رجوع
                </button>
                {send.error ? <Notice kind="error">{send.error}</Notice> : null}
              </div>
            </div>
          )}
        </div>
      ) : null}
    </div>
  );
}
