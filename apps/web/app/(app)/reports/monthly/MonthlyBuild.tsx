'use client';

import { useRouter } from 'next/navigation';
import { useState } from 'react';
import { btnPrimary, Card, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

/** إعداد تقرير حلقة لشهر: يُبنى من السجلات ثم يفتح صفحة التقرير. */
export function MonthlyBuild({ month, circles }: { month: string; circles: { id: string; name: string }[] }) {
  const router = useRouter();
  const { busy, error, ready, run } = useAction();
  const [circle, setCircle] = useState('');
  if (!circles.length) return null;
  return (
    <Card title="إعداد تقرير حلقة">
      <div className="flex flex-wrap items-end gap-2">
        <label className="text-sm">
          <span className="mb-1 block text-slate-600">الحلقة أو الدورة</span>
          <select value={circle} onChange={(e) => setCircle(e.target.value)} className={`${inputCls} min-w-72`}>
            <option value="">اختر</option>
            {circles.map((c) => (
              <option key={c.id} value={c.id}>
                {c.name}
              </option>
            ))}
          </select>
        </label>
        <button
          type="button"
          className={btnPrimary}
          disabled={!circle || busy || !ready}
          onClick={() => run(() => rpc<{ report: { id: string } }>('build_monthly_report', { p_circle: circle, p_period: month }), { refresh: false, onOk: (d) => router.push(`/reports/monthly/${d.report.id}`) })}
        >
          {busy ? 'جارٍ الإعداد…' : 'إعداد التقرير'}
        </button>
      </div>
      {error ? <div className="mt-3"><Notice kind="error">{error}</Notice></div> : null}
    </Card>
  );
}
