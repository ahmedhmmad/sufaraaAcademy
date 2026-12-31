'use client';

// D303 م-4 (spec/135 أ-4): حلقات المعلم السابقة في مركزه التي بقي طلابها بلا معلم، قبل أن يفتتح حلقة جديدة.
import { btnGhost, Card, Notice } from '@/components/ui';
import { circleLabel } from '@/lib/circle-label';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';
import type { VacantCircle } from '@/lib/vacant-circle';

export function PreviousCircles({ circles, centerNames }: { circles: VacantCircle[]; centerNames: Record<string, string> }) {
  return (
    <Card title="لك حلقة سابقة ينتظرها طلابها" className="mb-5 w-full">
      <p className="mb-3 text-sm text-ink-muted">كنت معلمها الرئيسي وما زال فيها طلاب بلا معلم. اطلب إعادتها بدل افتتاح حلقة جديدة، وإن أردت حلقة أخرى فأكمل النموذج.</p>
      <ul className="space-y-2">
        {circles.map((c) => <PreviousCircle key={c.id} circle={c} center={centerNames[c.center_id]} />)}
      </ul>
    </Card>
  );
}

function PreviousCircle({ circle: c, center }: { circle: VacantCircle; center: string | undefined }) {
  const { busy, error, ready, run } = useAction();
  return (
    <li className="space-y-2 rounded-xl border border-line bg-white p-3">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <div>
          <div className="font-bold text-navy">{circleLabel(c.name, c.group_note)}</div>
          <div className="text-xs text-ink-muted">{center ? `${center} · ` : ''}الطلاب: {c.students}</div>
        </div>
        {c.requested ? (
          <p role="status" className="text-sm font-bold text-ok-fg">أُرسل الطلب، وبانتظار مشرف المركز</p>
        ) : (
          <button type="button" className={btnGhost} disabled={busy || !ready} onClick={() => run(() => rpc('request_circle_return', { p_circle: c.id }))}>
            {busy ? 'جارٍ الإرسال…' : 'اطلب إعادة إسنادها'}
          </button>
        )}
      </div>
      {error ? <Notice kind="error">{error}</Notice> : null}
    </li>
  );
}
