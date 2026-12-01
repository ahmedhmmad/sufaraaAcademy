'use client';

import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { useState, type FormEvent } from 'react';
import { btnDanger, btnGhost, inputCls, Notice } from '@/components/ui';
import { adminApi, rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

interface ErasePreview {
  name: string;
  enrollments: number;
  attendance: number;
  work: number;
  exams: number;
  course_results: number;
  report_rows: number;
  kept_certificates: number;
  kept_rewards: number;
  orphan_guardians: { user_id: string; name: string }[];
}

/**
 * مسح الطالب نهائياً بطلبه أو بطلب ولي أمره (spec/94): لمدير النظام وحده. يعرض قبل التنفيذ ما سيُمسح وما يُستثنى،
 * ويطلب السبب ومن طلب وكتابة اسم الطالب للتأكيد. الفرض الفعلي في القاعدة (students.erase).
 */
export function StudentErase({ studentId, profileId }: { studentId: string; profileId: string }) {
  const router = useRouter();
  const load = useAction();
  const erase = useAction();
  const [preview, setPreview] = useState<ErasePreview | null>(null);
  const [typed, setTyped] = useState('');

  async function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const f = new FormData(e.currentTarget);
    await erase.run(
      () =>
        adminApi(`/students/${studentId}/erase`, {
          user_id: profileId,
          reason: String(f.get('reason') ?? ''),
          requested_by: String(f.get('requested_by') ?? ''),
          confirm_name: typed,
        }),
      { success: 'مُسح الطالب نهائياً', refresh: false, onOk: () => setTimeout(() => router.push('/students'), 1500) },
    );
  }

  if (!preview) {
    return (
      <div>
        <p className="text-xs text-ink-muted">إن طلب الطالب أو ولي أمره حذف الطالب وسجله: يُمسح نهائياً ولا يُستعاد.</p>
        <button
          type="button"
          className={`${btnDanger} mt-2`}
          disabled={load.busy || !load.ready}
          onClick={() => load.run(() => rpc<ErasePreview>('student_erase_preview', { p_student: studentId }), { refresh: false, onOk: setPreview })}
        >
          {load.busy ? '…' : 'مسح الطالب نهائياً بطلبه'}
        </button>
        {load.error ? <div className="mt-2"><Notice kind="error">{load.error}</Notice></div> : null}
      </div>
    );
  }

  const erased = [
    preview.enrollments ? `${preview.enrollments} تسجيلاً في الحلقات` : '',
    preview.attendance ? `${preview.attendance} سجل حضور` : '',
    preview.work ? `${preview.work} عملاً (حفظ/مراجعة)` : '',
    preview.exams ? `${preview.exams} نتيجة اختبار` : '',
    preview.course_results ? `${preview.course_results} نتيجة دورة` : '',
    preview.report_rows ? `${preview.report_rows} سطراً في التقارير الشهرية` : '',
  ].filter(Boolean);
  const kept = [
    preview.kept_certificates ? `${preview.kept_certificates} شهادة صادرة` : '',
    preview.kept_rewards ? `${preview.kept_rewards} مكافأة معتمدة أو مدفوعة` : '',
  ].filter(Boolean);
  const nameOk = typed.trim() === preview.name.trim();

  return (
    <form onSubmit={onSubmit} className="space-y-3">
      <Notice kind="error">
        <b>مسح نهائي لا يُتراجع عنه.</b> سيُحذف الطالب وحسابه وبياناته الشخصية وصلته بأولياء أمره
        {erased.length ? <>، ومعه: {erased.join('، ')}</> : null}.
      </Notice>
      {kept.length ? (
        <p className="text-sm text-ink">
          يبقى بلا اسمه (سياسة الخصوصية): {kept.join('، ')}؛ ويظهر صاحبها «طالب محذوف»، ولا يظهر اسمه في صفحة التحقق العامة.
        </p>
      ) : null}
      {preview.orphan_guardians.length ? (
        <p className="text-sm text-ink">
          لن يبقى لولي الأمر{' '}
          {preview.orphan_guardians.map((g, i) => (
            <span key={g.user_id}>
              {i ? '، ' : ''}
              <Link href={`/staff/${g.user_id}`} className="font-bold text-gold-700 underline">
                {g.name}
              </Link>
            </span>
          ))}{' '}
          ابن آخر في الأكاديمية؛ حسابه لا يُحذف تلقائياً، واحذفه من صفحته إن طلب ذلك.
        </p>
      ) : null}
      <fieldset className="flex flex-wrap gap-4 text-sm">
        <legend className="mb-1 text-sm font-bold text-gold-700">من طلب المسح :</legend>
        <label className="flex items-center gap-1.5">
          <input type="radio" name="requested_by" value="guardian" required defaultChecked /> ولي الأمر
        </label>
        <label className="flex items-center gap-1.5">
          <input type="radio" name="requested_by" value="student" /> الطالب نفسه
        </label>
      </fieldset>
      <div>
        <label htmlFor="erase-reason" className="text-sm font-bold text-gold-700">
          السبب :
        </label>
        <input
          id="erase-reason"
          name="reason"
          required
          minLength={3}
          maxLength={500}
          placeholder="مثلاً: طلب كتابي من ولي الأمر بتاريخ …"
          className={`${inputCls} mt-1`}
        />
        <p className="mt-1 text-xs text-ink-muted">لا تكتب اسم الطالب في السبب: يبقى السبب في سجل التدقيق.</p>
      </div>
      <div>
        <label htmlFor="erase-name" className="text-sm font-bold text-bad-fg">
          اكتب اسم الطالب «{preview.name}» للتأكيد :
        </label>
        <input id="erase-name" value={typed} onChange={(e) => setTyped(e.target.value)} className={`${inputCls} mt-1`} autoComplete="off" />
      </div>
      <div className="flex flex-wrap gap-2">
        <button type="submit" className={btnDanger} disabled={erase.busy || !erase.ready || !nameOk}>
          {erase.busy ? '…' : 'امسح الطالب نهائياً'}
        </button>
        <button type="button" className={btnGhost} onClick={() => setPreview(null)}>
          تراجع
        </button>
      </div>
      {erase.error ? <Notice kind="error">{erase.error}</Notice> : null}
      {erase.done ? <Notice kind="success">{erase.done}</Notice> : null}
    </form>
  );
}
