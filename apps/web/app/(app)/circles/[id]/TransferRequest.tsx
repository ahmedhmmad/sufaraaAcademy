'use client';

// طلب نقل طالب من المعلم (spec/49، D130): يعتمده مشرف المركز فيُنفَّذ النقل. وبين المراكز يعتمده بعده مشرف المركز المستقبِل (D154).
import Link from 'next/link';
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
  id: string; kind?: 'transfer' | 'join'; status: 'pending' | 'pending_target' | 'approved' | 'rejected' | 'cancelled' | 'void'; from: string; to: string; program: string | null; reason: string;
  requested_by: string | null; requested_at: string; decided_by: string | null; decided_at: string | null; note: string | null; mine: boolean; can_decide: boolean;
  student_id: string; student: string; from_center: string; to_center: string; cross_center: boolean; from_decided_by: string | null; from_decided_at: string | null;
}
const ST: Record<TransferRequestRow['status'], { label: string; tone: 'gold' | 'green' | 'red' | 'gray' }> = {
  pending: { label: 'ينتظر مشرف المركز', tone: 'gold' }, pending_target: { label: 'ينتظر المركز المستقبِل', tone: 'gold' }, approved: { label: 'اعتُمد ونُقل', tone: 'green' }, rejected: { label: 'رُفض', tone: 'red' },
  cancelled: { label: 'ألغاه المعلم', tone: 'gray' }, void: { label: 'سقط', tone: 'gray' },
};

/** الضم إلى دورة (D296): الطالب يبقى في مركزه وحلقته، فلا يقال «نُقل» */
const JOIN_LABEL: Partial<Record<TransferRequestRow['status'], string>> = { pending: 'ينتظر مشرف مركز الطالب', pending_target: 'ينتظر مشرف مركز الدورة', approved: 'انضم إلى الدورة' };
const isJoin = (r: TransferRequestRow) => r.kind === 'join';

function Decide({ r }: { r: TransferRequestRow }) {
  const { busy, error, ready, run } = useAction();
  return (
    <span className="flex flex-wrap gap-2">
      {r.can_decide ? (
        <>
          <button type="button" className={btnPrimary} disabled={busy || !ready}
            onClick={() => window.confirm(isJoin(r) ? `الموافقة على ضم ${r.student} (${r.from_center}) إلى دورة «${r.to}» في ${r.to_center}؟ يبقى في مركزه وحلقته.` : `اعتماد نقل ${r.student} من «${r.from}» إلى «${r.to}»${r.cross_center ? ` في ${r.to_center}` : ''}؟`) && run(() => rpc('decide_transfer_request', { p_id: r.id, p_approve: true }), { success: r.cross_center && r.status === 'pending' ? (isJoin(r) ? 'سُجّلت موافقتك' : 'أُرسل للمركز المستقبِل') : isJoin(r) ? 'انضم الطالب إلى الدورة' : 'نُقل الطالب' })}>
            {isJoin(r) ? 'الموافقة على الضم' : 'اعتماد النقل'}
          </button>
          <button type="button" className={btnDanger} disabled={busy || !ready}
            onClick={() => { const n = window.prompt('سبب الرفض (يُبلَّغ به مقدّم الطلب):'); if (n) void run(() => rpc('decide_transfer_request', { p_id: r.id, p_approve: false, p_note: n }), { success: 'رُفض الطلب' }); }}>
            رفض
          </button>
        </>
      ) : null}
      {r.mine && (r.status === 'pending' || r.status === 'pending_target') ? (
        <button type="button" className={btnGhost} disabled={busy || !ready} onClick={() => run(() => rpc('cancel_transfer_request', { p_id: r.id }), { success: 'أُلغي الطلب' })}>إلغاء طلبي</button>
      ) : null}
      {error ? <Notice kind="error">{error}</Notice> : null}
    </span>
  );
}

/** طلبات النقل: في صفحة الطالب، وفي قسم «طلبات النقل» بشاشة الطلاب (withStudent). المشرف يعتمد أو يرفض، ومقدّم الطلب يلغيه، والسجل للجميع */
export function TransferRequests({ rows, withStudent = false }: { rows: TransferRequestRow[]; withStudent?: boolean }) {
  const open = (r: TransferRequestRow) => r.status === 'pending' || r.status === 'pending_target';
  return (
    <ul className="space-y-2">
      {rows.map((r) => (
        <li key={r.id} className={`rounded-xl border p-3 text-sm ${open(r) ? 'border-gold bg-gold-soft' : 'border-line bg-white'}`}>
          <div className="flex flex-wrap items-center gap-2">
            {isJoin(r) ? <Badge tone="gold">ضم إلى دورة</Badge> : null}
            <Badge tone={ST[r.status].tone}>{(isJoin(r) && JOIN_LABEL[r.status]) || ST[r.status].label}</Badge>
            {withStudent ? (
              // المركز المستقبِل لا يرى الطالب قبل نقله، فاسمه بلا رابط
              r.status === 'pending_target' && r.can_decide ? (
                <b className="font-extrabold text-navy">{r.student}</b>
              ) : (
                <Link href={`/students/${r.student_id}`} className="font-extrabold text-navy hover:underline">{r.student}</Link>
              )
            ) : null}
            <b className="text-navy">{r.from} ← {r.to}</b>
            {r.cross_center ? <span className="font-bold text-gold-700">({isJoin(r) ? r.to_center : `${r.from_center} ← ${r.to_center}`})</span> : null}
            {r.program ? <span className="text-ink-muted">· تحفيظ - {r.program}</span> : null}
          </div>
          <p className="mt-1 text-ink">السبب: {r.reason}</p>
          <p className="text-xs text-ink-muted">
            طلبه {r.requested_by ?? '—'} في {r.requested_at.slice(0, 10)}
            {r.from_decided_by && r.cross_center ? ` · وافق مركزه ${r.from_decided_by}` : ''}
            {r.decided_at && !open(r) ? ` · ${r.decided_by ? `${r.status === 'approved' ? 'اعتمده' : 'قرّره'} ${r.decided_by}` : ''} ${r.decided_at.slice(0, 10)}` : ''}
            {r.note ? ` · ${r.note}` : ''}
          </p>
          {open(r) ? <div className="mt-2"><Decide r={r} /></div> : null}
        </li>
      ))}
    </ul>
  );
}
