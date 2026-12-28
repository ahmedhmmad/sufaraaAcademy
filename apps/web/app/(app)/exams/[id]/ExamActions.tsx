'use client';

import { useState, type FormEvent } from 'react';
import { btnDanger, btnGhost, btnPrimary, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { approvalMessage } from '@/lib/course-committee';
import { useAction } from '@/lib/use-action';

/** إجراءات الحالة: الانتقالات والاعتماد وإعادة الفتح. الفرض الفعلي (الصلاحية والنسخة) في الخادم. */
export function ExamActions({ examId, status, version, scheduledAt, examiners = [], examinerId, canReview = examiners.length > 0, departmentStep = false, returnable = true, cancellable = false }: { cancellable?: boolean; departmentStep?: boolean; returnable?: boolean; examId: string; status: string; version: number; scheduledAt: string | null; examiners?: { id: string; name: string }[]; examinerId?: string; canReview?: boolean }) {
  const { busy, error, done, ready, run, setDone } = useAction();
  const [reopening, setReopening] = useState(false);
  const [needDate, setNeedDate] = useState(false);
  const [returning, setReturning] = useState(false);
  const [examiner, setExaminer] = useState(examinerId ?? '');

  const move = (to: string, at?: string) => run(() => rpc('set_exam_status', { p_exam: examId, p_status: to, p_expected_version: version, p_scheduled_at: at ?? null }));

  const approve = () => run(() => rpc<{ status?: string; certificates?: { requested: number; skipped: number } }>('approve_exam', { p_exam: examId, p_expected_version: version }), { onOk: (d) => setDone(approvalMessage(d.certificates, d.status)) });

  async function onReturn(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const reason = String(new FormData(e.currentTarget).get('reason') ?? '');
    if (await run(() => rpc('return_exam', { p_exam: examId, p_reason: reason, p_expected_version: version }))) setReturning(false);
  }

  const returnControl = (label: string) =>
    returning ? (
      <form method="post" onSubmit={onReturn} className="flex flex-wrap items-center gap-2">
        <input name="reason" required minLength={3} maxLength={500} placeholder="سبب الإعادة" className={`${inputCls} w-56`} aria-label="سبب الإعادة" />
        <button type="submit" className={btnDanger} disabled={busy || !ready}>
          تأكيد الإعادة
        </button>
        <button type="button" className={btnGhost} onClick={() => setReturning(false)}>
          تراجع
        </button>
      </form>
    ) : (
      <button type="button" className={btnGhost} disabled={!ready} onClick={() => setReturning(true)}>
        {label}
      </button>
    );

  async function onReopen(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const reason = String(new FormData(e.currentTarget).get('reason') ?? '');
    const ok = await run(() => rpc('reopen_exam', { p_exam: examId, p_reason: reason, p_expected_version: version }));
    if (ok !== null) setReopening(false);
  }
  async function onSchedule(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const at = String(new FormData(e.currentTarget).get('at') ?? '');
    if (!at) return;
    const ok = await move('scheduled', new Date(at).toISOString());
    if (ok !== null) setNeedDate(false);
  }

  return (
    <div className="flex flex-wrap items-center gap-2">
      {status === 'pending_approval' && canReview ? (
        <>
          {examiners.length ? (
          <select value={examiner} onChange={(e) => setExaminer(e.target.value)} className={`${inputCls} w-52`} aria-label="من يرصد الدرجات">
            {examiners.map((x) => (
              <option key={x.id} value={x.id}>
                {x.name}
              </option>
            ))}
          </select>
          ) : null}
          <button type="button" className={btnPrimary} disabled={busy || !ready} onClick={() => run(() => rpc('review_exam', { p_exam: examId, p_approve: true, p_expected_version: version, p_examiner: examiner || null }))}>
            اعتماد الاختبار
          </button>
          <button type="button" className={btnDanger} disabled={busy || !ready} onClick={() => run(() => rpc('review_exam', { p_exam: examId, p_approve: false, p_expected_version: version }))}>
            رفض
          </button>
        </>
      ) : null}
      {status === 'draft' ? (
        <>
          {needDate || !scheduledAt ? (
            needDate ? (
              <form method="post" onSubmit={onSchedule} className="flex items-center gap-2">
                <input name="at" type="datetime-local" required className={`${inputCls} w-52`} aria-label="موعد الاختبار" />
                <button type="submit" className={btnPrimary} disabled={busy || !ready}>
                  جدولة
                </button>
              </form>
            ) : (
              <button type="button" className={btnPrimary} disabled={!ready} onClick={() => setNeedDate(true)}>
                جدولة
              </button>
            )
          ) : (
            <button type="button" className={btnPrimary} disabled={busy || !ready} onClick={() => move('scheduled')}>
              جدولة
            </button>
          )}
          <button type="button" className={btnDanger} disabled={busy || !ready} onClick={() => move('cancelled')}>
            إلغاء الاختبار
          </button>
        </>
      ) : null}
      {status === 'scheduled' ? (
        <button type="button" className={btnPrimary} disabled={busy || !ready} onClick={() => move('scoring')}>
          بدء الرصد
        </button>
      ) : null}
      {status === 'scheduled' && cancellable ? (
        <button type="button" className={btnDanger} disabled={busy || !ready} onClick={() => window.confirm('إلغاء هذا الاختبار؟') && move('cancelled')}>
          إلغاء الاختبار
        </button>
      ) : null}
      {status === 'reopened' ? (
        <button type="button" className={btnPrimary} disabled={busy || !ready} onClick={() => move('scoring')}>
          العودة إلى الرصد
        </button>
      ) : null}
      {status === 'scoring' ? (
        <button type="button" className={btnPrimary} disabled={busy || !ready} onClick={() => move('scored')}>
          إنهاء الرصد
        </button>
      ) : null}
      {status === 'scored' ? (
        <>
          <button type="button" className={btnPrimary} disabled={busy || !ready} onClick={approve}>
            اعتماد النتائج
          </button>
          {returnable ? returnControl('إعادة إلى الرصد') : null}
        </>
      ) : null}
      {status === 'pending_department' && departmentStep ? (
        <>
          <button type="button" className={btnPrimary} disabled={busy || !ready} onClick={approve}>
            اعتماد القسم
          </button>
          {returnControl('إعادة إلى مشرف المركز')}
        </>
      ) : null}
      {status === 'approved' ? (
        reopening ? (
          <form method="post" onSubmit={onReopen} className="flex flex-wrap items-center gap-2">
            <input name="reason" required minLength={3} maxLength={500} placeholder="سبب إعادة الفتح" className={`${inputCls} w-56`} aria-label="سبب إعادة الفتح" />
            <button type="submit" className={btnDanger} disabled={busy || !ready}>
              تأكيد إعادة الفتح
            </button>
            <button type="button" className={btnGhost} onClick={() => setReopening(false)}>
              تراجع
            </button>
          </form>
        ) : (
          <button type="button" className={btnGhost} disabled={!ready} onClick={() => setReopening(true)}>
            إعادة فتح الاختبار
          </button>
        )
      ) : null}
      {error ? <Notice kind="error">{error}</Notice> : done ? <Notice kind="success">{done}</Notice> : null}
    </div>
  );
}
