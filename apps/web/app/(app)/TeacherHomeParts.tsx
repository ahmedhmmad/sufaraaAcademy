'use client';

// أجزاء تفاعلية في شاشة المعلم الرئيسية (D144، تصميم فيجما 2026-11-21): زر إقرار الحضور في الترويسة، وإرسال ملخص اليوم بواتساب.
import { Icon } from '@/components/icons';
import { Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

export function HeaderAttendance({ recordedAt, excused, hasCircles }: { recordedAt: string | null; excused: boolean; hasCircles: boolean }) {
  const { busy, error, ready, run } = useAction();
  if (recordedAt) {
    const time = new Date(recordedAt).toLocaleTimeString('ar-EG', { hour: 'numeric', minute: '2-digit' });
    return (
      <span role="status" className="inline-flex h-8 items-center gap-1.5 whitespace-nowrap rounded-full border border-ok-bd/40 bg-ok-fg/25 px-3.5 text-[12px] font-bold tabular-nums text-ok-bg">
        <span aria-hidden="true">✓</span>
        <span>{excused ? 'معذور اليوم' : `سُجّل حضورك الساعة ${time}`}</span>
      </span>
    );
  }
  if (!hasCircles) return <span className="inline-flex h-8 items-center rounded-full bg-white/10 px-3.5 text-[12px] text-white/80">لا حلقة منعقدة لك اليوم</span>;
  return (
    <div className="space-y-2">
      <button
        type="button"
        disabled={busy || !ready}
        onClick={() => run(() => rpc('record_teacher_attendance', { p_client_op_id: crypto.randomUUID() }))}
        className="inline-flex h-8 items-center justify-center rounded-[10px] bg-gold-gradient px-4 text-[12.5px] font-bold text-navy-900 shadow-sm transition active:scale-[0.99] disabled:opacity-60"
      >
        {busy ? 'جارٍ التسجيل…' : 'تسجيل حضور المعلم'}
      </button>
      {error ? <Notice kind="error">{error}</Notice> : null}
    </div>
  );
}

/** يفتح واتساب برسالة الملخص جاهزة، ويختار المعلم جروب المركز ويرسل (spec/57 س2-أ) */
export function WhatsAppSummary({ text }: { text: string }) {
  return (
    <a
      href={`https://wa.me/?text=${encodeURIComponent(text)}`}
      target="_blank"
      rel="noopener noreferrer"
      className="mt-2.5 inline-flex h-8 w-full items-center justify-center gap-1.5 rounded-[9px] bg-gold-gradient px-3 text-[12px] font-bold text-navy-900 shadow-sm transition active:scale-[0.99]"
    >
      {Icon.mail('h-3.5 w-3.5')}
      <span>إرسال واتساب إلى جروب المركز</span>
    </a>
  );
}
