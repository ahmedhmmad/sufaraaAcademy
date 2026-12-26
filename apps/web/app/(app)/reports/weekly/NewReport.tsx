'use client';

import { useRouter } from 'next/navigation';
import { useState } from 'react';
import { btnGold, Field, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

export function NewReport({ weeks }: { weeks: { start: string; label: string }[] }) {
  const router = useRouter();
  const [week, setWeek] = useState(weeks[0]!.start);
  const { busy, error, ready, run } = useAction();
  const create = () =>
    run(() => rpc<{ id: string }>('create_weekly_admin_report', { p_week_start: week }), { refresh: false, onOk: (d) => router.push(`/reports/weekly/${d.id}`) });
  return (
    <div className="space-y-3">
      <div className="flex flex-wrap items-end gap-3">
        <div className="w-full max-w-md">
          <Field label="الأسبوع" htmlFor="wr-week">
            <select id="wr-week" className={inputCls} disabled={!ready || busy} value={week} onChange={(e) => setWeek(e.target.value)}>
              {weeks.map((w) => <option key={w.start} value={w.start}>{w.label}</option>)}
            </select>
          </Field>
        </div>
        <button type="button" className={btnGold} disabled={busy || !ready} onClick={create}>{busy ? 'جارٍ جلب الأرقام…' : 'إنشاء التقرير'}</button>
      </div>
      {error ? <Notice kind="error">{error}</Notice> : null}
    </div>
  );
}
