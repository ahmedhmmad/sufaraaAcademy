'use client';

import { useActionState, useState } from 'react';
import { btnPrimary, inputCls } from '@/components/ui';
import { submitApplication } from '../../applications/actions';

export function ApplyForm({ code, students, pricing, amount, currency }: {
  code: string; students: { id: string; name: string }[]; pricing: string; amount: number | null; currency: string | null;
}) {
  const [state, submit, pending] = useActionState(submitApplication.bind(null, code), { ok: false, message: '' });
  const [email, setEmail] = useState('');
  const [student, setStudent] = useState(students.length === 1 ? students[0]?.id ?? '' : '');
  const [language, setLanguage] = useState('ar');
  return (
    <form action={submit} className="space-y-4">
      <input type="hidden" name="pricing" value={pricing} />
      <input type="hidden" name="amount" value={amount ?? ''} />
      <input type="hidden" name="currency" value={currency ?? ''} />
      <div className="grid gap-4 md:grid-cols-2">
        <label className="text-sm font-bold">الطالب
          <select name="student" className={inputCls} value={student} onChange={(e) => setStudent(e.target.value)} required>
            <option value="">اختر الطالب</option>
            {students.map((item) => <option key={item.id} value={item.id}>{item.name}</option>)}
          </select>
        </label>
        <label className="text-sm font-bold">البريد لتأكيد الاشتراك
          <input name="email" type="email" dir="ltr" className={inputCls} value={email} onChange={(e) => setEmail(e.target.value)} maxLength={254} required />
        </label>
        <label className="text-sm font-bold">لغة رسالة التأكيد
          <select name="language" className={inputCls} value={language} onChange={(e) => setLanguage(e.target.value)}><option value="ar">العربية</option><option value="en">English</option></select>
        </label>
      </div>
      <p className="text-sm text-ink-muted">تراجع الإدارة الطلب وتحدّد المجموعة. يظهر الاشتراك في «دوراتي» بعد التفعيل.</p>
      <button type="submit" className={btnPrimary} disabled={pending}>{pending ? 'جارٍ الإرسال…' : 'إرسال طلب الالتحاق'}</button>
      {state.message && <p role="status" className="text-sm text-bad-fg">{state.message}</p>}
    </form>
  );
}
