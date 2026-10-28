'use client';

import { useState } from 'react';
import { Badge, btnDanger, btnGhost, btnPrimary, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

/** تغيير تصنيف الحلقة بين «تحفيظ» و«دورة»: التقييم والمتابعة يختلفان بينهما، فيطلب تأكيداً صريحاً. الفرض والقيود في الخادم. */
export function CircleTypeSwitch({ circleId, type, compact = false }: { circleId: string; type: string; compact?: boolean }) {
  const { busy, error, ready, run } = useAction();
  const [open, setOpen] = useState(false);
  const toCourse = type === 'hifz';
  const target = toCourse ? 'course' : 'hifz';
  return (
    <div className={compact ? 'w-full' : 'space-y-2'}>
      <div className="flex flex-wrap items-center gap-2">
        {compact ? null : <Badge tone={type === 'hifz' ? 'gold' : 'navy'}>{type === 'hifz' ? 'حلقة تحفيظ' : 'دورة'}</Badge>}
        <button type="button" className={btnGhost} aria-expanded={open} onClick={() => setOpen((v) => !v)}>
          {open ? 'إغلاق' : toCourse ? 'تصنيفها دورة' : 'تصنيفها حلقة تحفيظ'}
        </button>
      </div>
      {open ? (
        <div className="space-y-3 rounded-xl border border-gold/40 bg-gold-50 p-3 text-sm">
          <p className="font-bold text-primary-container">{toCourse ? 'تحويل الحلقة إلى دورة' : 'تحويل الدورة إلى حلقة تحفيظ'}</p>
          <p className="leading-7 text-ink-muted">
            {toCourse
              ? 'الدورة تُتابَع بالحضور وملاحظة المعلم فقط وبتقييم الدورات، بلا حفظ ومراجعة وأجزاء.'
              : 'حلقة التحفيظ تُتابَع بالحفظ والمراجعة وتقدم الأجزاء وباختبارات الأجزاء.'}{' '}
            لا يُسمح بالتحويل إن وُجدت فيها {toCourse ? 'أعمال حفظ مسجَّلة' : 'اختبارات دورات'} أو اختبارات من النوع الآخر.
          </p>
          <div className="flex flex-wrap items-center gap-2">
            <button type="button" className={toCourse ? btnPrimary : btnDanger} disabled={busy || !ready} onClick={() => run(() => rpc('set_circle_type', { p_circle: circleId, p_type: target }), { onOk: () => setOpen(false) })}>
              {busy ? '…' : 'تأكيد التحويل'}
            </button>
            <button type="button" className={btnGhost} onClick={() => setOpen(false)}>
              تراجع
            </button>
          </div>
          {error ? <Notice kind="error">{error}</Notice> : null}
        </div>
      ) : null}
    </div>
  );
}
