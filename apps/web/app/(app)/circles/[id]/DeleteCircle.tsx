'use client';

import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { useState } from 'react';
import { btnDanger, btnGhost, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';
import { AdminDeleteCircle } from './AdminDeleteCircle';

export interface CircleRecords {
  attendance: number;
  work: number;
  reports: number;
  exams: number;
}

/**
 * حذف حلقة أو دورة (D113، D115؛ ومدير النظام بـAdminDeleteCircle، spec/94). تُفرَّغ من الطلاب أولاً (رابط إلى تبويب الطلاب). وما له سجلات لا يحذفه إلا المدير
 * بتحذير صريح وكتابة كلمة «حذف»؛ ولغيره رابط إلى إيقافها (إلغاء «نشطة») بدل الحذف.
 */
export function DeleteCircle({
  circleId,
  name,
  isCourse,
  activeStudents,
  records,
  isAdmin,
  base,
}: {
  circleId: string;
  name: string;
  isCourse: boolean;
  activeStudents: number;
  records: CircleRecords;
  isAdmin: boolean;
  base: string;
}) {
  const router = useRouter();
  const { busy, error, ready, run } = useAction();
  const [confirm, setConfirm] = useState(false);
  const [typed, setTyped] = useState('');
  const word = isCourse ? 'الدورة' : 'الحلقة';
  // مدير النظام: حذف ناعم بطلابها أو بدونهم، والنهائي من «المحذوفات» (spec/94)
  if (isAdmin) return <AdminDeleteCircle circleId={circleId} name={name} isCourse={isCourse} activeStudents={activeStudents} />;
  const total =records.attendance + records.work + records.reports + records.exams;
  const parts = [
    records.attendance ? `${records.attendance} سجل حضور` : '',
    records.work ? `${records.work} عمل (حفظ/مراجعة)` : '',
    records.reports ? `${records.reports} تقرير شهري` : '',
    records.exams ? `${records.exams} اختبار` : '',
  ].filter(Boolean);
  const del = (force: boolean) =>
    run(() => rpc('delete_circle', { p_circle: circleId, p_force: force }), { refresh: false, onOk: () => router.push(isCourse ? '/sections/courses' : '/sections/hifz') });

  return (
    <div id="delete" className="rounded-xl border border-bad-bd/60 p-4">
      <h3 className="text-sm font-bold text-bad-fg">حذف {word}</h3>
      {activeStudents > 0 ? (
        <p className="mt-2 text-sm text-ink">
          فيها الآن {activeStudents} طالباً مسجَّلاً. أنهِ تسجيلهم أولاً من{' '}
          <Link href={`${base}?tab=students`} className="font-bold text-gold-700 underline">
            تبويب «الطلاب وتقدّمهم»
          </Link>
          ، ثم عد إلى هنا للحذف.
        </p>
      ) : total > 0 && !isAdmin ? (
        <p className="mt-2 text-sm text-ink">
          لها سجلات ({parts.join('، ')}) فلا تُحذف. أوقفها بدلاً من ذلك: ألغِ علامة «الحلقة نشطة» في{' '}
          <a href="#edit" className="font-bold text-gold-700 underline">
            نموذج تعديل البيانات أعلاه
          </a>{' '}
          واحفظ، فتختفي من القوائم والكشوف وتبقى سجلاتها. الحذف النهائي مع السجلات للمدير وحده.
        </p>
      ) : total > 0 ? (
        <div className="mt-2 space-y-2">
          <Notice kind="error">
            <b>تحذير: حذف نهائي لا يُتراجع عنه.</b> سيُحذف معها: {parts.join('، ')}. ويُعاد حساب تقدم طلابها بدون أعمالها. إن كان المقصود إخفاءها فقط فأوقفها من{' '}
            <a href="#edit" className="font-bold underline">
              نموذج تعديل البيانات
            </a>
            .
          </Notice>
          {!confirm ? (
            <button type="button" className={btnDanger} disabled={!ready} onClick={() => setConfirm(true)}>
              حذف {word} مع كل سجلاتها
            </button>
          ) : (
            <div className="flex flex-wrap items-center gap-2">
              <label htmlFor="del-confirm" className="text-sm font-bold text-bad-fg">
                اكتب «حذف» للتأكيد:
              </label>
              <input id="del-confirm" value={typed} onChange={(e) => setTyped(e.target.value)} className={`${inputCls} h-9 w-28`} />
              <button type="button" className={btnDanger} disabled={busy || !ready || typed.trim() !== 'حذف'} onClick={() => del(true)}>
                {busy ? '…' : `احذف «${name}» نهائياً`}
              </button>
              <button type="button" className={btnGhost} onClick={() => setConfirm(false)}>
                تراجع
              </button>
            </div>
          )}
        </div>
      ) : !confirm ? (
        <>
          <p className="mt-1 text-xs text-ink-muted">لما أُضيف خطأً: لا طلاب ولا سجلات فيها.</p>
          <button type="button" className={`${btnDanger} mt-3`} disabled={!ready} onClick={() => setConfirm(true)}>
            حذف {word}
          </button>
        </>
      ) : (
        <div className="mt-3 flex flex-wrap items-center gap-2">
          <span className="text-sm font-bold text-bad-fg">حذف «{name}» نهائياً؟</span>
          <button type="button" className={btnDanger} disabled={busy || !ready} onClick={() => del(false)}>
            {busy ? '…' : 'نعم، احذف'}
          </button>
          <button type="button" className={btnGhost} onClick={() => setConfirm(false)}>
            تراجع
          </button>
        </div>
      )}
      {error ? <div className="mt-2"><Notice kind="error">{error}</Notice></div> : null}
    </div>
  );
}
