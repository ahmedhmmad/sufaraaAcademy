'use client';

// إعادة حساب الإنجاز لكل طلاب التحفيظ (D174): من الموضع بالصفحات لمن عُرف موضعه، وبتراكم الأرباع لمن لم يُعرف.
// تُستعمل بعد النشر أو بعد تصحيح دفعة كبيرة؛ والتقارير المعتمدة والإجماليات المستوردة ولوحة الأوائل لا يمسّها الحساب.
import { useRouter } from 'next/navigation';
import { useState } from 'react';
import { btnGhost, btnPrimary } from '@/components/ui';
import { rpc } from '@/lib/client-api';

export function RecomputePanel() {
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [confirm, setConfirm] = useState(false);
  const [msg, setMsg] = useState<{ ok: boolean; text: string } | null>(null);

  async function go() {
    setBusy(true);
    setMsg(null);
    const r = await rpc<{ by_position: number; by_quarters: number }>('recompute_all_progress', { p_circle: null });
    setBusy(false);
    setConfirm(false);
    if (!r.ok) return setMsg({ ok: false, text: r.message });
    setMsg({ ok: true, text: `أُعيد حساب ${r.data.by_position + r.data.by_quarters} طالباً: ${r.data.by_position} من موضعهم بالصفحات، و${r.data.by_quarters} بلا موضع (بتراكم الأرباع).` });
    router.refresh();
  }

  return (
    <div className="space-y-2 border-t border-line pt-4">
      {confirm ? (
        <div className="flex flex-wrap items-center gap-2">
          <span className="text-sm font-bold text-navy">يعيد حساب الأجزاء المتمَّة والجزء الحالي لكل طلاب التحفيظ. خذ نسخة احتياطية أولاً.</span>
          <button type="button" className={btnPrimary} disabled={busy} onClick={() => void go()}>{busy ? 'جارٍ…' : 'نعم، أعد الحساب'}</button>
          <button type="button" className={btnGhost} disabled={busy} onClick={() => setConfirm(false)}>إلغاء</button>
        </div>
      ) : (
        <button type="button" className={btnGhost} onClick={() => setConfirm(true)}>إعادة حساب الإنجازات لكل الطلاب</button>
      )}
      {msg ? <p className={`text-sm font-bold ${msg.ok ? 'text-ok-fg' : 'text-bad-fg'}`}>{msg.text}</p> : null}
    </div>
  );
}
