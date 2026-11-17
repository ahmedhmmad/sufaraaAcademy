'use client';

import { useRouter } from 'next/navigation';
import { useState } from 'react';
import { btnDanger, btnGhost, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

/** حذف حلقة أو دورة أُضيفت خطأً (D113): تُفرَّغ من الطلاب أولاً، ولا تُحذف ما دامت لها أعمال أو حضور أو تقارير (تُوقَف بدل ذلك) */
export function DeleteCircle({ circleId, name, isCourse, activeStudents }: { circleId: string; name: string; isCourse: boolean; activeStudents: number }) {
  const router = useRouter();
  const { busy, error, ready, run } = useAction();
  const [confirm, setConfirm] = useState(false);
  const word = isCourse ? 'الدورة' : 'الحلقة';
  return (
    <div className="rounded-xl border border-bad-bd/60 p-4">
      <h3 className="text-sm font-bold text-bad-fg">حذف {word}</h3>
      <p className="mt-1 text-xs text-ink-muted">
        لما أُضيف خطأً فقط. أنهِ تسجيل كل طلابها أولاً؛ وإن كان لها حضور أو أعمال أو تقارير فلا تُحذف، بل ألغِ «نشطة» فتختفي من القوائم وتبقى سجلاتها.
      </p>
      {activeStudents > 0 ? (
        <p className="mt-2 text-xs font-bold text-bad-fg">فيها الآن {activeStudents} طالباً مسجَّلاً: أنهِ تسجيلهم أولاً.</p>
      ) : !confirm ? (
        <button type="button" className={`${btnDanger} mt-3`} disabled={!ready} onClick={() => setConfirm(true)}>
          حذف {word}
        </button>
      ) : (
        <div className="mt-3 flex flex-wrap items-center gap-2">
          <span className="text-sm font-bold text-bad-fg">حذف «{name}» نهائياً؟</span>
          <button
            type="button"
            className={btnDanger}
            disabled={busy || !ready}
            onClick={() => run(() => rpc('delete_circle', { p_circle: circleId }), { refresh: false, onOk: () => router.push(isCourse ? '/sections/courses' : '/sections/hifz') })}
          >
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
