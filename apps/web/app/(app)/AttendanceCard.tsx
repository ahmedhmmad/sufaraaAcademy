'use client';

import { Icon } from '@/components/icons';
import { Badge, btnGold, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

/** بطاقة إقرار حضور المعلم على الرئيسية: زر واحد، ولا تُفتح أعمال الطلاب قبله (الفرض في الخادم). */
export function AttendanceCard({ recordedAt, hasCircles, excused }: { recordedAt: string | null; hasCircles: boolean; excused: boolean }) {
  const { busy, error, ready, run } = useAction();
  const time = recordedAt ? new Date(recordedAt).toLocaleTimeString('ar-EG', { hour: '2-digit', minute: '2-digit' }) : null;

  return (
    <section className="relative overflow-hidden rounded-2xl border border-line bg-white p-5 shadow-card">
      <div className="pointer-events-none absolute -start-10 -top-10 h-40 w-40 rounded-full bg-gold/10 blur-3xl" aria-hidden="true" />
      <div className="relative flex flex-wrap items-center justify-between gap-4">
        <div className="flex min-w-0 items-start gap-4">
          <span className={`flex h-14 w-14 shrink-0 items-center justify-center rounded-2xl ${recordedAt ? 'bg-ok-bg text-ok-fg' : 'bg-gold-100 text-gold-700'}`}>{Icon.check('h-7 w-7')}</span>
          <div className="min-w-0">
            <div className="flex flex-wrap items-center gap-2">
              <h2 className="text-xl font-extrabold text-primary-container">إقرار حضور المعلم</h2>
              {recordedAt ? <Badge tone="green">{excused ? 'معذور (تصحيح إداري)' : 'سُجّل حضورك'}</Badge> : hasCircles ? <Badge tone="gold">بانتظار الإقرار</Badge> : <Badge tone="gray">لا حلقة اليوم</Badge>}
            </div>
            <p className="mt-1 max-w-xl text-sm text-ink-muted">
              {recordedAt
                ? `سُجّل حضورك الساعة ${time}. أُتيحت لك أعمال الطلاب في حلقاتك المنعقدة اليوم.`
                : hasCircles
                  ? 'لا تُفتح أعمال الطلاب قبل إقرارك بالحضور. يُسجَّل مرة واحدة في اليوم مهما تعددت حلقاتك.'
                  : 'ليس لك حلقة منعقدة مجدولة اليوم، فلا يلزم تسجيل حضور.'}
            </p>
          </div>
        </div>
        {!recordedAt && hasCircles ? (
          <div className="flex flex-col items-end gap-2">
            <button type="button" className={btnGold} disabled={busy || !ready} onClick={() => run(() => rpc('record_teacher_attendance', { p_client_op_id: crypto.randomUUID() }))}>
              {Icon.check('h-5 w-5')} {busy ? 'جارٍ التسجيل…' : 'أُقرّ بحضوري اليوم'}
            </button>
            {error ? <Notice kind="error">{error}</Notice> : null}
          </div>
        ) : null}
      </div>
    </section>
  );
}
