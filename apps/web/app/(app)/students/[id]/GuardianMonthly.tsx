'use client';

// زر «إرسال لولي الأمر» في آخر بطاقة «إنجاز الطالب» (D157): يرسل ملخص الشهر من رقم الأكاديمية عبر مسار D146،
// فيصل مع أول دورة للمؤقّت (خلال 5 دقائق). معطَّل بسببه إن أُوقف الإرسال في الإعدادات أو لا رقم لولي الأمر.
import { useEffect, useState } from 'react';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

export interface GuardianMonthlyState {
  enabled: boolean;
  has_phone: boolean;
  last: { status: string; due_at: string | null; sent_at: string | null; error: string | null } | null;
}

const time = (iso: string) => new Date(iso).toLocaleString('en-GB', { day: '2-digit', month: '2-digit', hour: '2-digit', minute: '2-digit' }).replace(',', '');

export function GuardianMonthlyButton({ studentId, initial }: { studentId: string; initial: GuardianMonthlyState }) {
  const [s, setS] = useState(initial);
  const { busy, error, ready, run } = useAction();
  const waiting = s.last?.status === 'pending' || s.last?.status === 'sending';

  // يتجدد وضع الإرسال كل دقيقة ما دام ينتظر المؤقّت
  useEffect(() => {
    if (!waiting) return;
    const t = setInterval(async () => {
      const r = await rpc<GuardianMonthlyState>('guardian_monthly_status', { p_student: studentId });
      if (r.ok && r.data) setS(r.data);
    }, 60_000);
    return () => clearInterval(t);
  }, [waiting, studentId]);

  const note = !s.enabled
    ? 'الإرسال لأولياء الأمور موقوف في الإعدادات'
    : !s.has_phone
      ? 'لا رقم واتساب لولي الأمر'
      : waiting
        ? 'سيُرسل خلال دقائق'
        : s.last?.status === 'sent' && s.last.sent_at
          ? `آخر إرسال ${time(s.last.sent_at)}`
          : s.last?.status === 'failed'
            ? `تعذّر الإرسال${s.last.error ? `: ${s.last.error}` : ''}`
            : null;

  return (
    <div className="mt-3 border-t border-line pt-3">
      <button
        type="button"
        disabled={busy || !ready || !s.enabled || !s.has_phone || waiting}
        onClick={() =>
          run(() => rpc<{ status: string; due_at: string }>('queue_guardian_monthly', { p_student: studentId }), {
            refresh: false,
            onOk: (d) => setS({ ...s, last: { status: d.status, due_at: d.due_at, sent_at: null, error: null } }),
          })
        }
        className="inline-flex h-10 w-full items-center justify-center gap-2 rounded-xl bg-gold-gradient px-4 text-sm font-extrabold text-navy-900 shadow-sm transition active:scale-[0.99] disabled:opacity-55"
      >
        {busy ? 'جارٍ الإرسال…' : 'إرسال التقرير الشهري لولي الأمر'}
      </button>
      {error ? <p className="mt-1 text-xs text-bad-fg">{error}</p> : note ? <p className="mt-1 text-xs text-ink-muted">{note}</p> : null}
    </div>
  );
}
