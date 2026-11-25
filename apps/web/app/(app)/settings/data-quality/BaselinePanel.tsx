'use client';

// تطبيق نقطة الانطلاق (D173، spec/71 م-3): تجربة أولاً بعدد من يُطبَّق ومن لا موضع له، ثم التطبيق بتأكيد.
// خذ نسخة احتياطية من القاعدة قبل التطبيق؛ وإعادة التطبيق تعيد الحساب من البيانات الحالية.
import { useRouter } from 'next/navigation';
import { useState } from 'react';
import { btnGhost, btnPrimary, inputCls } from '@/components/ui';
import { rpc } from '@/lib/client-api';

interface Result { apply: boolean; effective_date: string; counts: Record<string, number> }

export function BaselinePanel() {
  const router = useRouter();
  const [date, setDate] = useState('2027-01-01');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [dry, setDry] = useState<Result | null>(null);
  const [done, setDone] = useState<Result | null>(null);
  const [confirm, setConfirm] = useState(false);

  async function go(apply: boolean) {
    setBusy(true);
    setError(null);
    const r = await rpc<Result>('apply_baselines', { p_circle: null, p_effective: date, p_apply: apply });
    setBusy(false);
    if (!r.ok) return setError(r.message);
    if (apply) {
      setDone(r.data);
      setDry(null);
      setConfirm(false);
      router.refresh();
    } else setDry(r.data);
  }

  return (
    <div className="space-y-3 border-t border-line pt-4">
      <div className="flex flex-wrap items-end gap-3">
        <label className="block">
          <span className="mb-1 block text-sm font-bold text-gold-700">تاريخ الانطلاق :</span>
          <input type="date" dir="ltr" value={date} onChange={(e) => { setDate(e.target.value); setDry(null); }} className={inputCls} />
        </label>
        <button type="button" className={btnGhost} disabled={busy || !date} onClick={() => void go(false)}>{busy ? '…' : 'تجربة (بلا حفظ)'}</button>
      </div>
      <p className="text-xs text-ink-muted">
        يُحسب لكل طالب تحفيظ قائم: الأجزاء المتمَّة قبل جزء آخر موضعه في تسلسل اتجاهه، وتقدير ما حفظه من جزئه، وتُعاد إتماماته منها. والحفظ الجديد المسجَّل قبل التاريخ يبقى في التقارير ولا يُحسب في التقدم.
      </p>
      {dry ? (
        <div className="rounded-xl border border-line bg-navy-50 p-4 text-sm">
          <p className="font-bold text-navy">
            التجربة بتاريخ {dry.effective_date}: يُطبَّق على <b>{dry.counts.would_apply ?? 0}</b> طالباً، و<b>{dry.counts.no_position ?? 0}</b> بلا موضع لا يُمَسّون.
          </p>
          {confirm ? (
            <div className="mt-3 flex flex-wrap items-center gap-2">
              <span className="font-bold text-bad-fg">تأكد أن نسخة احتياطية أُخذت. يغيّر هذا إتمامات الأجزاء وتقدم كل الطلاب المذكورين.</span>
              <button type="button" className={btnPrimary} disabled={busy} onClick={() => void go(true)}>{busy ? 'جارٍ التطبيق…' : 'نعم، طبّق'}</button>
              <button type="button" className={btnGhost} disabled={busy} onClick={() => setConfirm(false)}>إلغاء</button>
            </div>
          ) : (
            <button type="button" className={`${btnPrimary} mt-3`} disabled={busy || !(dry.counts.would_apply ?? 0)} onClick={() => setConfirm(true)}>تطبيق نقطة الانطلاق</button>
          )}
        </div>
      ) : null}
      {done ? (
        <p className="rounded-xl border border-ok-bd bg-ok-bg px-4 py-2.5 text-sm font-bold text-ok-fg">
          طُبِّقت نقطة الانطلاق بتاريخ {done.effective_date} على {done.counts.applied ?? 0} طالباً.
        </p>
      ) : null}
      {error ? <p role="alert" className="rounded-xl border border-bad-bd bg-bad-bg px-4 py-2.5 text-sm font-bold text-bad-fg">{error}</p> : null}
    </div>
  );
}
