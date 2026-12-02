'use client';
// D243 / spec/100: حالة التسجيل لكل تسجيل (مسجّل، متوقف، منقطع) — الشارة وزر التغيير.
// التغيير مباشر دون موافقة (المعلم لحلقته والمشرف ومدير المركز)، والقاعدة تتحقق من الصلاحية وتُبلغ المشرفين.
import { useState } from 'react';
import { Badge, btnGhost, btnPrimary, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

export type EnrollmentStateValue = 'regular' | 'paused' | 'lapsed';
export type EnrollmentStateInfo = {
  attendance_state?: string | null;
  pause_reason?: string | null;
  expected_return?: string | null;
  state_since?: string | null;
};

export const ENROLLMENT_STATE_LABEL: Record<string, string> = {
  regular: 'مسجّل',
  'paused/temporary': 'متوقف (إجازة)',
  'paused/intermittent': 'متوقف (متقطّع)',
  lapsed: 'منقطع',
};

export function enrollmentStateKey(s: EnrollmentStateInfo): string {
  const st = s.attendance_state ?? 'regular';
  return st === 'paused' ? `paused/${s.pause_reason ?? 'intermittent'}` : st;
}

/** الشارة: لا شيء للمسجّل، وذهبية للمتوقف، وكحلية فاتحة للمنقطع */
export function EnrollmentStateBadge({ s, showRegular = false }: { s: EnrollmentStateInfo; showRegular?: boolean }) {
  const key = enrollmentStateKey(s);
  if (key === 'regular' && !showRegular) return null;
  const tone = key === 'lapsed' ? 'gray' : key === 'regular' ? 'green' : 'amber';
  const label = ENROLLMENT_STATE_LABEL[key] ?? key;
  const until = key === 'paused/temporary' && s.expected_return ? ` حتى ${s.expected_return}` : '';
  return (
    <span title={s.state_since ? `منذ ${s.state_since}` : undefined}>
      <Badge tone={tone}>{label + until}</Badge>
    </span>
  );
}

function isoDate(d: Date) {
  return d.toISOString().slice(0, 10);
}

export function EnrollmentStateButton({ enrollmentId, current, studentName }: { enrollmentId: string; current: EnrollmentStateInfo; studentName?: string }) {
  const [open, setOpen] = useState(false);
  const [choice, setChoice] = useState(enrollmentStateKey(current));
  const [ret, setRet] = useState('');
  const [reason, setReason] = useState('');
  const [problem, setProblem] = useState<string | null>(null);
  const { run, busy, error, ready } = useAction();

  const today = new Date();
  const minRet = isoDate(new Date(today.getFullYear(), today.getMonth(), today.getDate() + 1, 12));
  const maxRet = isoDate(new Date(today.getFullYear(), today.getMonth() + 1, today.getDate() - 1, 12));

  if (!open) {
    return (
      <button type="button" className={btnGhost} onClick={() => setOpen(true)} disabled={!ready}>
        تغيير الحالة
      </button>
    );
  }

  const [state, pause] = choice.split('/') as [EnrollmentStateValue, string | undefined];
  // الزر مفعّل دائماً: ما ينقص يُذكر بوضوح بدل زر لا يستجيب
  const submit = () => {
    if (pause === 'temporary' && !ret) return setProblem('اختر تاريخ العودة المتوقَّع');
    setProblem(null);
    return run(
      () =>
        rpc('set_enrollment_state', {
          p_enrollment: enrollmentId,
          p_state: state,
          p_pause_reason: pause ?? null,
          p_expected_return: pause === 'temporary' ? ret || null : null,
          p_reason: reason.trim() || null,
        }),
      { onOk: () => setOpen(false), success: 'حُفظت الحالة' },
    );
  };

  return (
    <div className="mt-2 grid gap-2 rounded-xl border border-gold-200 bg-gold-soft p-3 text-start">
      {studentName ? <div className="text-sm font-bold text-navy">حالة تسجيل {studentName}</div> : null}
      <label className="grid gap-1 text-xs font-bold text-gold-700">
        الحالة
        <select className={inputCls} value={choice} onChange={(e) => setChoice(e.target.value)}>
          {Object.entries(ENROLLMENT_STATE_LABEL).map(([k, v]) => (
            <option key={k} value={k}>{v}</option>
          ))}
        </select>
      </label>
      {pause === 'temporary' ? (
        <label className="grid gap-1 text-xs font-bold text-gold-700">
          تاريخ العودة المتوقَّع (الإجازة أقل من شهر)
          <input type="date" className={inputCls} min={minRet} max={maxRet} value={ret} onChange={(e) => { setRet(e.target.value); setProblem(null); }} required />
        </label>
      ) : null}
      <label className="grid gap-1 text-xs font-bold text-gold-700">
        السبب (اختياري)
        <input className={inputCls} value={reason} maxLength={500} onChange={(e) => { setReason(e.target.value); setProblem(null); }} placeholder="مثال: سفر مع الأسرة" />
      </label>
      {problem ? <Notice kind="error">{problem}</Notice> : null}
      {error ? <Notice kind="error">{error}</Notice> : null}
      <p className="text-xs text-ink-muted">يُطبَّق التغيير مباشرة، ويُبلَّغ مشرف المركز ومشرف التحفيظ أو الدورات.</p>
      <div className="flex gap-2">
        <button type="button" className={btnPrimary} disabled={busy} onClick={submit}>
          حفظ
        </button>
        <button type="button" className={btnGhost} onClick={() => setOpen(false)} disabled={busy}>
          إلغاء
        </button>
      </div>
    </div>
  );
}

/** D244: المتوقف إجازةً والمنقطع لا يُسجَّل لهما حضور ولا غياب (والقاعدة تتخطاه أيضاً)؛ والمتقطّع يُسجَّل حضوره */
export function attendanceBlocked(s: EnrollmentStateInfo): boolean {
  const key = enrollmentStateKey(s);
  return key === 'lapsed' || key === 'paused/temporary';
}

export function AttendanceBlockedNote({ s }: { s: EnrollmentStateInfo }) {
  if (!attendanceBlocked(s)) return null;
  const label = ENROLLMENT_STATE_LABEL[enrollmentStateKey(s)];
  return <p className="text-xs font-bold text-gold-700">{label}: غيّر الحالة إلى «مسجّل» لتسجيل حضوره</p>;
}
