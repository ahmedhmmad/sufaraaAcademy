'use client';

import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { useState } from 'react';
import { btnDanger, btnGhost, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

/**
 * حذف حلقة أو دورة أُنشئت خطأً، لمدير النظام (spec/94): حذف ناعم بطلابها أو بدونهم. تُنهى تسجيلات طلابها فيها،
 * وتبقى سجلاتها كلها محفوظة، وتختفي من القوائم والأرشيف؛ ومن «المحذوفات» تُستعاد أو تُحذف نهائياً.
 */
export function AdminDeleteCircle({ circleId, name, isCourse, activeStudents }: { circleId: string; name: string; isCourse: boolean; activeStudents: number }) {
  const router = useRouter();
  const { busy, error, ready, run } = useAction();
  const [confirm, setConfirm] = useState(false);
  const [typed, setTyped] = useState('');
  const [reason, setReason] = useState('');
  const word = isCourse ? 'الدورة' : 'الحلقة';

  return (
    <div id="delete" className="rounded-xl border border-bad-bd/60 p-4">
      <h3 className="text-sm font-bold text-bad-fg">حذف {word} (مدير النظام)</h3>
      <p className="mt-1 text-sm text-ink">
        لما أُنشئ خطأً.{' '}
        {activeStudents > 0 ? <b>فيها {activeStudents} طالباً مسجَّلاً: تُنهى تسجيلاتهم فيها، ويبقون في الأكاديمية بحلقاتهم الأخرى. </b> : null}
        يبقى حضورها وأعمالها واختباراتها وتقاريرها محفوظة، وتختفي من القوائم والكشوف والأرشيف. ومن{' '}
        <Link href="/circles/deleted" className="font-bold text-gold-700 underline">
          المحذوفات
        </Link>{' '}
        تُستعاد كما كانت أو تُحذف نهائياً. وإن كانت مربوطة بشعبة في الركيزة فُكّ ربطها، فتُنشئ المزامنة التالية بدلها.
      </p>
      {!confirm ? (
        <button type="button" className={`${btnDanger} mt-3`} disabled={!ready} onClick={() => setConfirm(true)}>
          حذف {word}
        </button>
      ) : (
        <div className="mt-3 space-y-2">
          <div>
            <label htmlFor="del-reason" className="text-sm font-bold text-gold-700">
              السبب :
            </label>
            <input id="del-reason" value={reason} onChange={(e) => setReason(e.target.value)} maxLength={500} placeholder="مثلاً: أُنشئت مكررة" className={`${inputCls} mt-1`} />
          </div>
          <div className="flex flex-wrap items-center gap-2">
            <label htmlFor="del-confirm" className="text-sm font-bold text-bad-fg">
              اكتب «حذف» للتأكيد :
            </label>
            <input id="del-confirm" value={typed} onChange={(e) => setTyped(e.target.value)} className={`${inputCls} h-9 w-28`} />
            <button
              type="button"
              className={btnDanger}
              disabled={busy || !ready || typed.trim() !== 'حذف' || reason.trim().length < 3}
              onClick={() =>
                run(() => rpc('soft_delete_circle', { p_circle: circleId, p_reason: reason.trim() }), {
                  refresh: false,
                  onOk: () => router.push('/circles/deleted'),
                })
              }
            >
              {busy ? '…' : `احذف «${name}»`}
            </button>
            <button type="button" className={btnGhost} onClick={() => setConfirm(false)}>
              تراجع
            </button>
          </div>
        </div>
      )}
      {error ? <div className="mt-2"><Notice kind="error">{error}</Notice></div> : null}
    </div>
  );
}
