'use client';

// نموذج «نقل الطالب» (D154، spec/64 §7): من أي تسجيل له يحق للمستخدم نقله، إلى حلقة من النوع نفسه في مركزه أو في مركز آخر، مع البرنامج والسبب.
// داخل المركز ينفَّذ فوراً بلا موافقة (D300)، وبين المراكز يعتمده مشرف مركزه ثم المستقبِل؛ وما يملكه مقدّم الطلب من موافقات يُحتسب.
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { useState } from 'react';
import { btnPrimary, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';
import { useHifzPrograms } from '@/lib/use-hifz-programs';

export interface TransferSource {
  enrollmentId: string;
  circle: string;
  centers: { center_id: string; center: string; circles: { id: string; name: string; type: 'hifz' | 'course'; programs: string[] }[] }[];
}

const DONE: Record<string, string> = {
  approved: 'نُقل الطالب.',
  pending: 'أُرسل الطلب إلى مشرف المركز، ويبقى الطالب في حلقته حتى يعتمده.',
  pending_target: 'أُرسل الطلب إلى مشرف المركز المستقبِل، ويبقى الطالب في حلقته حتى يعتمده.',
};

function F({ label, children }: { label: string; children: React.ReactNode }) {
  return (
    <label className="block">
      <span className="mb-1.5 block text-sm font-bold text-gold-700">{label}</span>
      {children}
    </label>
  );
}

export function TransferForm({ studentId, sources }: { studentId: string; sources: TransferSource[] }) {
  const router = useRouter();
  const { busy, error, ready, run } = useAction();
  const { rows, name } = useHifzPrograms();
  const [src, setSrc] = useState(sources[0]!.enrollmentId);
  const source = sources.find((s) => s.enrollmentId === src) ?? sources[0]!;
  const [centerId, setCenterId] = useState(source.centers[0]?.center_id ?? '');
  const [to, setTo] = useState('');
  const [program, setProgram] = useState('');
  const [reason, setReason] = useState('');
  const [result, setResult] = useState<string | null>(null);
  const center = source.centers.find((c) => c.center_id === centerId) ?? source.centers[0];
  const target = center?.circles.find((c) => c.id === to);
  const progs = target?.type === 'hifz' ? target.programs.filter((p) => rows.find((r) => r.code === p)?.active !== false) : [];
  const cross = !!center && center.center_id !== source.centers[0]?.center_id;
  const chosenProgram = progs.length ? program || (progs.includes('hifz') ? 'hifz' : progs[0]!) : null;

  if (result)
    return (
      <div className="space-y-4 rounded-2xl border border-gold bg-gold-soft p-5">
        <p className="text-base font-bold text-navy">{result}</p>
        <Link href={`/students/${studentId}`} className={btnPrimary}>العودة إلى ملف الطالب</Link>
      </div>
    );

  return (
    <form
      onSubmit={(e) => {
        e.preventDefault();
        void run(() => rpc<{ status: string }>('request_student_transfer', { p_enrollment: src, p_to_circle: to, p_program: chosenProgram, p_reason: reason }), {
          onOk: (r) => {
            setResult(DONE[r.status] ?? 'أُرسل الطلب.');
            router.refresh();
          },
        });
      }}
      className="space-y-5 rounded-2xl border border-line bg-white p-5 shadow-card sm:p-6"
    >
      <div className="grid gap-4 md:grid-cols-2">
        {sources.length > 1 ? (
          <F label="من :">
            <select value={src} onChange={(e) => { setSrc(e.target.value); setTo(''); setProgram(''); }} className={inputCls}>
              {sources.map((s) => <option key={s.enrollmentId} value={s.enrollmentId}>{s.circle}</option>)}
            </select>
          </F>
        ) : (
          <F label="من :">
            <input readOnly value={source.circle} className={`${inputCls} bg-paper`} />
          </F>
        )}
        <F label="إلى مركز :">
          <select value={center?.center_id ?? ''} onChange={(e) => { setCenterId(e.target.value); setTo(''); setProgram(''); }} className={inputCls}>
            {source.centers.map((c, i) => <option key={c.center_id} value={c.center_id}>{c.center}{i === 0 ? ' (مركزه الحالي)' : ''}</option>)}
          </select>
        </F>
        <F label="إلى :">
          <select required value={to} onChange={(e) => { setTo(e.target.value); setProgram(''); }} className={inputCls}>
            <option value="">اختر</option>
            {center?.circles.map((c) => <option key={c.id} value={c.id}>{c.type === 'course' ? 'دورة: ' : 'تحفيظ: '}{c.name}</option>)}
          </select>
        </F>
        {progs.length > 1 ? (
          <F label="البرنامج في الحلقة الجديدة :">
            <select value={chosenProgram ?? ''} onChange={(e) => setProgram(e.target.value)} className={inputCls}>
              {progs.map((p) => <option key={p} value={p}>{name(p)}</option>)}
            </select>
          </F>
        ) : null}
      </div>
      <F label={cross ? 'سبب النقل :' : 'سبب النقل (اختياري) :'}>
        <textarea required={cross} minLength={cross ? 3 : undefined} maxLength={500} rows={2} value={reason} onChange={(e) => setReason(e.target.value)} className={inputCls} />
      </F>
      <p className="text-sm text-ink-muted">
        {cross
          ? 'نقل إلى مركز آخر: يعتمده مشرف مركز الطالب ثم مشرف المركز المستقبِل، ثم يُنقل بسجله كاملاً.'
          : 'ينتقل الطالب فوراً بسجله كاملاً بلا موافقة، ويُشعَر المشرف ومعلم الحلقة الأخرى. ولا تتأثر تسجيلاته الأخرى.'}
      </p>
      {error ? <Notice kind="error">{error}</Notice> : null}
      <div className="flex flex-wrap items-center gap-3">
        <button type="submit" disabled={busy || !ready || !to || (cross && reason.trim().length < 3)} className={btnPrimary}>
          {busy ? (cross ? 'جارٍ الإرسال…' : 'جارٍ النقل…') : cross ? 'إرسال طلب النقل' : 'نقل الطالب الآن'}
        </button>
        <Link href={`/students/${studentId}`} className="text-sm font-bold text-ink-muted hover:text-navy">إلغاء</Link>
      </div>
    </form>
  );
}
