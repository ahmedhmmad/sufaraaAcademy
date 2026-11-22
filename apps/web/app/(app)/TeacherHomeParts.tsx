'use client';

// أجزاء تفاعلية في شاشة المعلم الرئيسية (D144، وبتصميم D149 وD151): زر إقرار الحضور تحت الاسم، وإرسال ملخص اليوم بواتساب.
import { Icon } from '@/components/icons';
import { Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

export function HeaderAttendance({ recordedAt, timeZone, excused, hasCircles }: { recordedAt: string | null; timeZone: string; excused: boolean; hasCircles: boolean }) {
  const { busy, error, ready, run } = useAction();
  if (recordedAt) {
    const time = new Date(recordedAt).toLocaleTimeString('ar-EG', { hour: 'numeric', minute: '2-digit', timeZone });
    return (
      <span role="status" className="inline-flex h-12 w-full items-center justify-center gap-2 whitespace-nowrap rounded-xl border-2 border-ok-bd/70 bg-ok-fg/30 px-6 text-[15px] font-extrabold tabular-nums text-ok-bg sm:w-auto">
        {Icon.check('h-5 w-5')}
        <span>{excused ? 'معذور اليوم' : `سُجّل حضورك الساعة ${time}`}</span>
      </span>
    );
  }
  if (!hasCircles) return <span className="inline-flex h-12 items-center rounded-xl bg-white/10 px-5 text-sm font-bold text-white/85">لا حلقة منعقدة لك اليوم</span>;
  return (
    <div className="space-y-2">
      <button
        type="button"
        disabled={busy || !ready}
        onClick={() => run(() => rpc('record_teacher_attendance', { p_client_op_id: crypto.randomUUID() }))}
        className="inline-flex h-12 w-full items-center justify-center gap-2 rounded-xl bg-gold-gradient px-8 text-base font-extrabold text-navy-900 shadow-lift ring-2 ring-gold-200/60 transition hover:brightness-105 active:scale-[0.99] disabled:opacity-60 sm:w-auto"
      >
        {Icon.check('h-5 w-5')}
        {busy ? 'جارٍ التسجيل…' : 'تسجيل الحضور'}
      </button>
      {error ? <Notice kind="error">{error}</Notice> : null}
    </div>
  );
}

/** يفتح واتساب برسالة الملخص جاهزة، ويختار المعلم جروب المركز ويرسل (spec/57 س2-أ) */
export function WhatsAppSummary({ text, label }: { text: string; label?: string }) {
  return (
    <a
      href={`https://wa.me/?text=${encodeURIComponent(text)}`}
      target="_blank"
      rel="noopener noreferrer"
      className="inline-flex min-h-10 w-full items-center justify-center gap-1.5 rounded-[10px] bg-gold-gradient px-4 text-[13px] sm:w-auto font-bold text-navy-900 shadow-sm transition active:scale-[0.99]"
    >
      {Icon.mail('h-3.5 w-3.5')}
      <span>{label ?? 'إرسال واتساب إلى جروب المركز'}</span>
    </a>
  );
}
