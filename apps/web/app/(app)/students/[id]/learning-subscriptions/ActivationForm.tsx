'use client';

import { useActionState, useState } from 'react';
import { buttonClass, inputClass } from '@/components/AuthShell';
import { activateSubscription } from './actions';

export type EnrollmentOption = { id: string; course: string; start_date: string };

export function ActivationForm({ studentId, today, options }: {
  studentId: string;
  today: string;
  options: EnrollmentOption[];
}) {
  const [state, action, pending] = useActionState(activateSubscription.bind(null, studentId), { success: false, message: '' });
  const [payment, setPayment] = useState('free');
  const [enrollment, setEnrollment] = useState(options[0]?.id ?? '');
  const firstDate = options.find((option) => option.id === enrollment)?.start_date;

  return (
    <form action={action} className="space-y-4">
      <div className="grid gap-4 md:grid-cols-2">
        <label className="space-y-1 text-sm font-bold">
          <span>الدورة أو الحلقة</span>
          <select className={inputClass} name="enrollment" value={enrollment} onChange={(e) => setEnrollment(e.target.value)}>
            {options.map((option) => <option key={option.id} value={option.id}>{option.course}</option>)}
          </select>
        </label>
        <label className="space-y-1 text-sm font-bold">
          <span>بداية الاشتراك الشهري</span>
          <input type="date" className={inputClass} name="start" defaultValue={today} min={firstDate} max={today} required />
        </label>
        <label className="space-y-1 text-sm font-bold">
          <span>البريد الذي سيستلم التأكيد</span>
          <input type="email" className={inputClass} dir="ltr" name="email" maxLength={254} required />
        </label>
        <label className="space-y-1 text-sm font-bold">
          <span>لغة رسالة التأكيد</span>
          <select className={inputClass} name="language" defaultValue="ar">
            <option value="ar">العربية</option>
            <option value="en">English</option>
          </select>
        </label>
        <label className="space-y-1 text-sm font-bold">
          <span>طريقة التفعيل</span>
          <select className={inputClass} name="payment" value={payment} onChange={(e) => setPayment(e.target.value)}>
            <option value="free">اشتراك مجاني</option>
            <option value="verified_payment">تم التحقق من السداد</option>
          </select>
        </label>
        {payment === 'verified_payment' ? (
          <label className="space-y-1 text-sm font-bold">
            <span>مرجع السداد</span>
            <input className={inputClass} name="reference" maxLength={120} required />
          </label>
        ) : null}
      </div>
      <button type="submit" className={buttonClass} disabled={pending}>{pending ? 'جارٍ التفعيل…' : 'تفعيل الاشتراك وإرسال التأكيد'}</button>
      {state.message ? <p role="status" className={state.success ? 'text-sm text-ok-fg' : 'text-sm text-red-700'}>{state.message}</p> : null}
    </form>
  );
}
