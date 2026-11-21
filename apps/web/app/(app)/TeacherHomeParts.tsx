'use client';

// أجزاء تفاعلية في شاشة المعلم الرئيسية (D144): زر إقرار الحضور في الترويسة، واختيار الحلقة حين تتعدد، وإرسال ملخص اليوم بواتساب.
import { useRouter } from 'next/navigation';
import { useState } from 'react';
import { Icon } from '@/components/icons';
import { Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

export function HeaderAttendance({ recordedAt, excused, hasCircles }: { recordedAt: string | null; excused: boolean; hasCircles: boolean }) {
  const { busy, error, ready, run } = useAction();
  if (recordedAt) {
    const time = new Date(recordedAt).toLocaleTimeString('ar-EG', { hour: '2-digit', minute: '2-digit' });
    return (
      <span className="inline-flex h-11 items-center gap-2 rounded-xl bg-white/15 px-4 text-sm font-bold text-white">
        {Icon.check('h-5 w-5')} {excused ? 'معذور اليوم (تصحيح إداري)' : `سُجّل حضورك الساعة ${time}`}
      </span>
    );
  }
  if (!hasCircles) return <span className="inline-flex h-11 items-center rounded-xl bg-white/10 px-4 text-sm text-white/80">لا حلقة منعقدة لك اليوم</span>;
  return (
    <div className="space-y-2">
      <button
        type="button"
        disabled={busy || !ready}
        onClick={() => run(() => rpc('record_teacher_attendance', { p_client_op_id: crypto.randomUUID() }))}
        className="inline-flex h-11 items-center gap-2 rounded-xl border border-gold/40 bg-gold-gradient px-5 text-sm font-bold text-navy-900 shadow-sm disabled:opacity-60"
      >
        {Icon.check('h-5 w-5')} {busy ? 'جارٍ التسجيل…' : 'تسجيل حضور المعلم'}
      </button>
      {error ? <Notice kind="error">{error}</Notice> : null}
    </div>
  );
}

export function CirclePick({ circles, className }: { circles: { id: string; name: string; day: string; sheet: string }[]; className: string }) {
  const router = useRouter();
  const [id, setId] = useState(circles[0]?.id ?? '');
  const c = circles.find((x) => x.id === id) ?? circles[0]!;
  return (
    <>
      <label className="sr-only" htmlFor="th-circle">
        الحلقة
      </label>
      <select id="th-circle" value={id} onChange={(e) => setId(e.target.value)} className="h-10 rounded-xl border border-line bg-white px-3 text-sm font-bold text-navy">
        {circles.map((x) => (
          <option key={x.id} value={x.id}>
            {x.name}
          </option>
        ))}
      </select>
      <button type="button" onClick={() => router.push(c.day)} className={className}>
        الدخول للحلقة {Icon.arrow('h-4 w-4')}
      </button>
      <button type="button" onClick={() => router.push(c.sheet)} className={className}>
        سجل الحلقة {Icon.arrow('h-4 w-4')}
      </button>
    </>
  );
}

/** يفتح واتساب برسالة الملخص جاهزة، ويختار المعلم جروب المركز ويرسل (spec/57 س2-أ) */
export function WhatsAppSummary({ text }: { text: string }) {
  return (
    <a
      href={`https://wa.me/?text=${encodeURIComponent(text)}`}
      target="_blank"
      rel="noopener noreferrer"
      className="inline-flex h-11 w-full items-center justify-center gap-2 rounded-xl bg-navy px-4 text-sm font-bold text-white hover:bg-navy-900"
    >
      إرسال واتساب إلى جروب المركز
    </a>
  );
}
