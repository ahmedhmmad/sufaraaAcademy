'use client';

import { useMemo, useState } from 'react';
import { arabicIncludes } from '@/lib/arabic';
import { btnGhost, btnGold, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

export interface SupervisorOption {
  id: string;
  name: string;
  username: string | null;
  inCenter: boolean;
}

/**
 * تعيين مشرف المركز (D101): مشرف واحد للمركز، والتعيين الجديد يحلّ محل السابق وتنتقل للمشرف كل صلاحيات مركزه.
 * خطوتان صريحتان: اختيار الشخص ثم تأكيد الاستبدال إن كان للمركز مشرف.
 */
export function AppointSupervisor({ centerId, centerName, currentName, options }: { centerId: string; centerName: string; currentName: string | null; options: SupervisorOption[] }) {
  const { busy, error, ready, run } = useAction();
  const [open, setOpen] = useState(false);
  const [q, setQ] = useState('');
  const [picked, setPicked] = useState<string>('');

  const shown = useMemo(() => {
    const t = q.trim().toLowerCase();
    return options.filter((o) => !t || arabicIncludes(o.name, t) || (o.username ?? '').toLowerCase().includes(t));
  }, [options, q]);
  const chosen = options.find((o) => o.id === picked);

  if (!open) {
    return (
      <button type="button" className={btnGold} disabled={!ready} onClick={() => setOpen(true)}>
        {currentName ? 'تغيير مشرف المركز' : 'تعيين مشرف للمركز'}
      </button>
    );
  }

  return (
    <div className="w-full space-y-3 rounded-2xl border border-gold/60 bg-gold-soft p-4">
      <div className="flex flex-wrap items-end gap-3">
        <label className="min-w-56 flex-1 text-sm">
          <span className="mb-1 block font-bold text-navy">ابحث في حسابات الطاقم</span>
          <input value={q} onChange={(e) => setQ(e.target.value)} placeholder="الاسم أو اسم الدخول" className={inputCls} />
        </label>
        <label className="min-w-64 flex-1 text-sm">
          <span className="mb-1 block font-bold text-navy">المشرف الجديد</span>
          <select value={picked} onChange={(e) => setPicked(e.target.value)} className={inputCls} size={1}>
            <option value="" disabled>
              اختر حساباً
            </option>
            {[true, false].map((inCenter) => {
              const group = shown.filter((o) => o.inCenter === inCenter);
              return group.length ? (
                <optgroup key={String(inCenter)} label={inCenter ? 'من طاقم هذا المركز' : 'حسابات أخرى في الأكاديمية'}>
                  {group.map((o) => (
                    <option key={o.id} value={o.id}>
                      {o.name}
                      {o.username ? ` (${o.username})` : ''}
                    </option>
                  ))}
                </optgroup>
              ) : null;
            })}
          </select>
        </label>
      </div>
      <p className="text-xs text-ink-muted">لا حساب مناسباً؟ أضف عضواً جديداً للطاقم أولاً من الأسفل (معلماً أو موظفاً)، ثم عيّنه مشرفاً هنا.</p>

      {chosen ? (
        <Notice kind="info">
          {currentName
            ? `سيصير ${chosen.name} مشرفاً لمركز «${centerName}» ويحلّ محل ${currentName}، فيُنهى إشرافه وتنتقل كل صلاحيات المركز إلى ${chosen.name}.`
            : `سيصير ${chosen.name} مشرفاً لمركز «${centerName}» وتنتقل إليه كل صلاحيات المركز.`}
        </Notice>
      ) : null}

      <div className="flex flex-wrap items-center gap-2">
        <button
          type="button"
          className={btnGold}
          disabled={!chosen || busy || !ready}
          onClick={() => run(() => rpc('appoint_center_supervisor', { p_center: centerId, p_user: picked }), { onOk: () => setOpen(false) })}
        >
          {busy ? 'جارٍ التعيين…' : currentName ? 'تأكيد الاستبدال' : 'تأكيد التعيين'}
        </button>
        <button type="button" className={btnGhost} disabled={busy} onClick={() => setOpen(false)}>
          إلغاء
        </button>
        {error ? <Notice kind="error">{error}</Notice> : null}
      </div>
    </div>
  );
}
