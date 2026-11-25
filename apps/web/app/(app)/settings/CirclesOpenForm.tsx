'use client';

// فتح الحلقات للمعلمين بلا جدول (D171، spec/70): مفتاح مؤقت للأكاديمية كلها، ويُطفأ بعد ضبط الجداول.
import { useState } from 'react';
import { btnPrimary } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

export function CirclesOpenForm({ initial }: { initial: boolean }) {
  const [open, setOpen] = useState(initial);
  const { busy, error, done, ready, run } = useAction();
  return (
    <form
      className="space-y-3"
      onSubmit={(e) => {
        e.preventDefault();
        void run(() => rpc('set_circles_open', { p_open: open }), { success: 'حُفظ الإعداد' });
      }}
    >
      {(
        [
          [true, 'مفتوحة كل يوم', 'كل حلقة مُسنَدة تقبل إقرار المعلم وحضور الطلاب والرصد في أي يوم ضمن نافذة المركز، بجدول أو بدونه. ويُعدّ اليوم الذي سُجّل فيه حضور أو رصد يومَ انعقاد في التقارير'],
          [false, 'حسب الجدول', 'الرصد في أيام جدول الحلقة فقط (القاعدة الأصلية). اختره بعد ضبط جداول الحلقات كلها'],
        ] as const
      ).map(([k, label, hint]) => (
        <label key={String(k)} className="flex items-start gap-2 text-sm">
          <input type="radio" name="circles_open" className="mt-1 h-4 w-4 accent-gold" checked={open === k} onChange={() => setOpen(k)} />
          <span>
            <b className="text-navy">{label}</b>
            <span className="block text-xs text-ink-muted">{hint}</span>
          </span>
        </label>
      ))}
      {error ? <p role="alert" className="text-sm font-bold text-bad-fg">{error}</p> : done ? <p className="text-sm font-bold text-ok-fg">{done}</p> : null}
      <button type="submit" className={btnPrimary} disabled={busy || !ready}>
        {busy ? 'جارٍ الحفظ…' : 'حفظ'}
      </button>
    </form>
  );
}
