'use client';

// طلب نقل طالب من المعلم (spec/49، D130): يعتمده مشرف المركز فيُنفَّذ النقل.
import { useState } from 'react';
import { Badge, btnDanger, btnGhost, btnPrimary, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';
import { useHifzPrograms } from '@/lib/use-hifz-programs';

export interface TransferTarget { id: string; name: string; type: 'hifz' | 'course'; programs: string[] }

export function TransferRequestButton({ enrollmentId, studentName, targets, pending }: { enrollmentId: string; studentName: string; targets: TransferTarget[]; pending: boolean }) {
  const { busy, error, done, ready, run } = useAction();
  const [open, setOpen] = useState(false);
  const [to, setTo] = useState('');
  const [program, setProgram] = useState('');
  const [reason, setReason] = useState('');
  const { rows, name } = useHifzPrograms();
  const target = targets.find((t) => t.id === to);
  const progs = target?.type === 'hifz' ? target.programs.filter((p) => rows.find((r) => r.code === p)?.active !== false) : [];
  if (pending) return <Badge tone="gold">طلب نقل ينتظر المشرف</Badge>;
  if (done) return <Badge tone="green">أُرسل طلب النقل</Badge>;
  if (!open) return <button type="button" className={btnGhost} onClick={() => setOpen(true)}>طلب نقل</button>;
  return (
    <div className="min-w-72 space-y-2 rounded-xl border border-gold bg-gold-soft p-3 text-sm">
      <p className="font-bold text-navy">نقل {studentName} إلى:</p>
      <select aria-label="الحلقة المنقول إليها" value={to} onChange={(e) => { setTo(e.target.value); setProgram(''); }} className={inputCls}>
        <option value="">اختر حلقة أو دورة في المركز</option>
        {targets.map((t) => <option key={t.id} value={t.id}>{t.type === 'course' ? 'دورة: ' : 'تحفيظ: '}{t.name}</option>)}
      </select>
      {progs.length > 1 ? (
        <select aria-label="البرنامج في الحلقة الجديدة" value={program || (progs.includes('hifz') ? 'hifz' : progs[0])} onChange={(e) => setProgram(e.target.value)} className={inputCls}>
          {progs.map((p) => <option key={p} value={p}>تحفيظ - {name(p)}</option>)}
        </select>
      ) : null}
      <textarea aria-label="سبب النقل" rows={2} value={reason} onChange={(e) => setReason(e.target.value)} placeholder="سبب النقل (يراه المشرف)" className={inputCls} />
      <div className="flex gap-2">
        <button type="button" className={btnPrimary} disabled={busy || !ready || !to || reason.trim().length < 3}
          onClick={() => run(() => rpc('request_student_transfer', { p_enrollment: enrollmentId, p_to_circle: to, p_program: progs.length ? program || (progs.includes('hifz') ? 'hifz' : progs[0]) : null, p_reason: reason }), { success: 'أُرسل' })}>
          إرسال للمشرف
        </button>
        <button type="button" className={btnGhost} onClick={() => setOpen(false)}>إلغاء</button>
      </div>
      <p className="text-xs text-ink-muted">يبقى الطالب في حلقتك حتى يعتمد مشرف المركز النقل.</p>
      {error ? <Notice kind="error">{error}</Notice> : null}
    </div>
  );
}

export interface TransferRequestRow {
  id: string; status: 'pending' | 'approved' | 'rejected' | 'cancelled' | 'void'; from: string; to: string; program: string | null; reason: string;
  requested_by: string | null; requested_at: string; decided_by: string | null; decided_at: string | null; note: string | null; mine: boolean; can_decide: boolean;
}
const ST: Record<TransferRequestRow['status'], { label: string; tone: 'gold' | 'green' | 'red' | 'gray' }> = {
  pending: { label: 'ينتظر المشرف', tone: 'gold' }, approved: { label: 'اعتُمد ونُقل', tone: 'green' }, rejected: { label: 'رُفض', tone: 'red' },
  cancelled: { label: 'ألغاه المعلم', tone: 'gray' }, void: { label: 'سقط', tone: 'gray' },
};

function Decide({ r }: { r: TransferRequestRow }) {
  const { busy, error, ready, run } = useAction();
  return (
    <span className="flex flex-wrap gap-2">
      {r.can_decide ? (
        <>
          <button type="button" className={btnPrimary} disabled={busy || !ready}
            onClick={() => window.confirm(`اعتماد نقل الطالب من «${r.from}» إلى «${r.to}»؟`) && run(() => rpc('decide_transfer_request', { p_id: r.id, p_approve: true }), { success: 'نُقل الطالب' })}>
            اعتماد النقل
          </button>
          <button type="button" className={btnDanger} disabled={busy || !ready}
            onClick={() => { const n = window.prompt('سبب الرفض (يُبلَّغ به المعلم):'); if (n) void run(() => rpc('decide_transfer_request', { p_id: r.id, p_approve: false, p_note: n }), { success: 'رُفض الطلب' }); }}>
            رفض
          </button>
        </>
      ) : null}
      {r.mine && r.status === 'pending' ? (
        <button type="button" className={btnGhost} disabled={busy || !ready} onClick={() => run(() => rpc('cancel_transfer_request', { p_id: r.id }), { success: 'أُلغي الطلب' })}>إلغاء طلبي</button>
      ) : null}
      {error ? <Notice kind="error">{error}</Notice> : null}
    </span>
  );
}

/** طلبات نقل الطالب في صفحته: المشرف يعتمد أو يرفض، والمعلم يلغي طلبه، والسجل للجميع */
export function TransferRequests({ rows }: { rows: TransferRequestRow[] }) {
  return (
    <ul className="space-y-2">
      {rows.map((r) => (
        <li key={r.id} className={`rounded-xl border p-3 text-sm ${r.status === 'pending' ? 'border-gold bg-gold-soft' : 'border-line bg-white'}`}>
          <div className="flex flex-wrap items-center gap-2">
            <Badge tone={ST[r.status].tone}>{ST[r.status].label}</Badge>
            <b className="text-navy">{r.from} ← {r.to}</b>
            {r.program ? <span className="text-ink-muted">· تحفيظ - {r.program}</span> : null}
          </div>
          <p className="mt-1 text-ink">السبب: {r.reason}</p>
          <p className="text-xs text-ink-muted">
            طلبه {r.requested_by ?? '—'} في {r.requested_at.slice(0, 10)}
            {r.decided_at && r.status !== 'pending' ? ` · ${r.decided_by ? `${r.status === 'approved' ? 'اعتمده' : 'قرّره'} ${r.decided_by}` : ''} ${r.decided_at.slice(0, 10)}` : ''}
            {r.note ? ` · ${r.note}` : ''}
          </p>
          {r.status === 'pending' ? <div className="mt-2"><Decide r={r} /></div> : null}
        </li>
      ))}
    </ul>
  );
}
