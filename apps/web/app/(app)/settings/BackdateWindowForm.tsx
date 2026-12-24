'use client';

// مهلة التسجيل لأيام سابقة (spec/124): رقم واحد للأكاديمية كلها، لمدير النظام وحده.
import { useState } from 'react';
import { Field, btnPrimary, inputCls } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

export function BackdateWindowForm({ initial }: { initial: number }) {
  const [days, setDays] = useState(String(initial));
  const { busy, error, done, ready, run } = useAction();
  const n = Number(days);
  const valid = days.trim() !== '' && Number.isInteger(n) && n >= 0 && n <= 90;
  return (
    <form
      className="space-y-3"
      onSubmit={(e) => {
        e.preventDefault();
        if (valid) void run(() => rpc('set_backdate_window', { p_days: n }), { success: 'حُفظ الإعداد' });
      }}
    >
      <Field label="عدد الأيام السابقة المسموح للمعلم بالتسجيل فيها" htmlFor="backdate-days">
        <input id="backdate-days" type="number" inputMode="numeric" min={0} max={90} step={1} required className={`${inputCls} max-w-32`} value={days} onChange={(e) => setDays(e.target.value)} />
      </Field>
      <p className="text-xs leading-6 text-ink-muted">
        من 0 (اليوم فقط) إلى 90، والأسبوع = 7. تسري على الموقع وتطبيق المعلم: إقرار الحضور، وحضور الطلاب، والتسميع، والرصد الأسبوعي. ولا تقيّد من يملك صلاحية «تسجيل الأعمال للأيام السابقة».
      </p>
      {valid && n < 7 ? <p className="text-xs font-bold text-warn-fg">بأقل من 7 أيام قد لا يستطيع معلم الرصد الأسبوعي تسجيل أسبوع انتهى قبلها.</p> : null}
      {error ? <p role="alert" className="text-sm font-bold text-bad-fg">{error}</p> : done ? <p className="text-sm font-bold text-ok-fg">{done}</p> : null}
      <button type="submit" className={btnPrimary} disabled={busy || !ready || !valid}>
        {busy ? 'جارٍ الحفظ…' : 'حفظ'}
      </button>
    </form>
  );
}
