'use client';

// D296 (spec/130): طلب ضم طالب من مركز آخر إلى الدورة. يوافق مشرف مركزه ثم مشرف مركز الدورة، ويبقى في مركزه وحلقته.
import { useState } from 'react';
import { btnPrimary, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

export function JoinRequest({ circleId, circleName, student }: { circleId: string; circleName: string; student: { id: string; full_name: string; center: string } }) {
  const { busy, error, done, ready, run } = useAction();
  const [reason, setReason] = useState('');
  return (
    <div className="space-y-3 rounded-xl border border-gold bg-gold-soft p-4">
      <div className="text-lg font-bold text-navy">{student.full_name}</div>
      <p className="text-sm text-ink">طالب في {student.center}. يوافق مشرف مركزه ثم مشرف مركزك، فينضم إلى الدورة ويبقى في حلقته ومركزه.</p>
      {done ? (
        <Notice kind="success">{done}</Notice>
      ) : (
        <>
          <textarea aria-label="سبب الضم" rows={2} maxLength={500} value={reason} onChange={(e) => setReason(e.target.value)} placeholder="سبب الضم (يراه المشرفان)" className={inputCls} />
          <button type="button" className={btnPrimary} disabled={busy || !ready || reason.trim().length < 3}
            onClick={() => run(() => rpc('request_course_join', { p_circle: circleId, p_student: student.id, p_reason: reason }), { success: 'أُرسل طلب الضم، ومتابعته في «الطلاب»', refresh: false })}>
            {busy ? 'جارٍ الإرسال…' : `طلب ضمه إلى «${circleName}»`}
          </button>
        </>
      )}
      {error ? <Notice kind="error">{error}</Notice> : null}
    </div>
  );
}
