'use client';

import { useState, type FormEvent } from 'react';
import { Badge, btnPrimary, Empty, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

export interface Snapshot {
  criteria: {
    items: { key: string; label: string; weight: number; max: number }[];
    penalties?: { mistake?: number; hesitation?: number };
    pass_mark: number;
  };
}
interface Result {
  scores: Record<string, number>;
  mistakes: number;
  hesitations: number;
  notes: string | null;
  total: number;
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
  const items = snapshot.criteria.items;
  const editable = status === 'scoring';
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
        const raw = (d.scores[it.key] ?? '').trim();
        const n = Number(raw);
        if (raw === '' || !Number.isFinite(n)) return setLocalError(`أكمل درجات كل البنود للطالب «${r.name}» (أرقام فقط)`);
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
      <div className="overflow-x-auto rounded-lg border border-slate-200">
        <table className="w-full min-w-[40rem] border-collapse text-sm">
          <thead className="bg-slate-50 text-slate-600">
            <tr>
              <th className="px-3 py-2 text-right font-medium">المختبَر</th>
              {items.map((it) => (
                <th key={it.key} className="px-2 py-2 text-right font-medium">
                  {it.label} <span className="text-xs text-slate-400">/ {it.max}</span>
                </th>
              ))}
              <th className="px-2 py-2 text-right font-medium">أخطاء</th>
              <th className="px-2 py-2 text-right font-medium">تنبيهات</th>
              <th className="px-3 py-2 text-right font-medium">النتيجة (من الخادم)</th>
            </tr>
          </thead>
          <tbody className="divide-y divide-slate-100">
            {rows.map((r) => {
              const d = drafts[r.student_id]!;
              return (
                <tr key={r.student_id}>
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
                  <td className="px-2 py-2">
                    <input aria-label={`أخطاء — ${r.name}`} inputMode="numeric" dir="ltr" disabled={!editable} value={d.mistakes} onChange={(e) => patch(r.student_id, { mistakes: e.target.value })} className={`${inputCls} w-16 text-left`} />
                  </td>
                  <td className="px-2 py-2">
                    <input aria-label={`تنبيهات — ${r.name}`} inputMode="numeric" dir="ltr" disabled={!editable} value={d.hesitations} onChange={(e) => patch(r.student_id, { hesitations: e.target.value })} className={`${inputCls} w-16 text-left`} />
                  </td>
                  <td className="px-3 py-2">
                    {r.result ? (
                      <span className="whitespace-nowrap">
                        <span className="tabular-nums font-medium">{r.result.total}</span> {r.result.grade}{' '}
                        <Badge tone={r.result.passed ? 'green' : 'red'}>{r.result.passed ? 'ناجح' : 'راسب'}</Badge>
                        {d.dirty ? <span className="ms-1 text-xs text-slate-500">(تعديل غير محفوظ)</span> : null}
                      </span>
                    ) : (
                      <span className="text-slate-400">لم يُرصد</span>
                    )}
                  </td>
                </tr>
              );
            })}
          </tbody>
        </table>
      </div>
      {snapshot.criteria.penalties ? (
        <p className="text-xs text-slate-500">
          يُخصم {snapshot.criteria.penalties.mistake ?? 0} عن كل خطأ و{snapshot.criteria.penalties.hesitation ?? 0} عن كل تنبيه. المجموع والتقدير والنجاح يحسبها الخادم عند الحفظ.
        </p>
      ) : null}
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
