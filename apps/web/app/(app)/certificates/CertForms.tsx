'use client';

import { useRouter } from 'next/navigation';
import { useState } from 'react';
import { btnDanger, btnGhost, btnPrimary, Field, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

import { CERT_KIND as KIND_AR } from '@/lib/labels';

async function post(url: string, init?: RequestInit): Promise<string | null> {
  try {
    const res = await fetch(url, { method: 'POST', ...init });
    if (res.ok) return null;
    const j = (await res.json().catch(() => ({}))) as { message_ar?: string };
    return j.message_ar ?? 'تعذّر تنفيذ الطلب';
  } catch {
    return 'تعذّر الاتصال بالخادم';
  }
}

interface Template { id: string; name: string; kind: string; title: string }
interface Candidate { student_id: string; student: string; related_id: string; related: string; grade: string | null; score: number | null }

/** طلب شهادة: اختيار القالب، ثم المؤهَّلون آلياً (دورة، ختم، جزء) أو طالب وتبرير (تكريم، إجازة) */
export function RequestCertificate({ templates, students }: { templates: Template[]; students: { id: string; name: string }[] }) {
  const router = useRouter();
  const { busy, error, done, ready, run } = useAction();
  const [tpl, setTpl] = useState('');
  const [cands, setCands] = useState<Candidate[] | null>(null);
  const [student, setStudent] = useState('');
  const [why, setWhy] = useState('');
  const t = templates.find((x) => x.id === tpl);
  const manual = t && (t.kind === 'honor' || t.kind === 'ijazah');
  const request = (student_id: string, related: string | null, justification: string | null) =>
    run(() => rpc<{ id: string; status: string }>('request_certificate', { p_template: tpl, p_student: student_id, p_related: related, p_justification: justification }), {
      success: 'أُرسل الطلب',
      onOk: async (r) => {
        if (r.status === 'rendering') await post(`/api/v1/certificates/${r.id}/issue`);
        setCands((c) => (c ? c.filter((x) => x.student_id !== student_id || x.related_id !== related) : c));
        router.refresh();
      },
    });

  return (
    <div className="space-y-4">
      <Field label="القالب" htmlFor="ct-tpl">
        <select
          id="ct-tpl"
          value={tpl}
          className={inputCls}
          onChange={async (e) => {
            setTpl(e.target.value);
            setCands(null);
            const nt = templates.find((x) => x.id === e.target.value);
            if (nt && nt.kind !== 'honor' && nt.kind !== 'ijazah') {
              const r = await rpc<Candidate[]>('certificate_candidates', { p_template: e.target.value });
              setCands(r.ok ? r.data : []);
            }
          }}
        >
          <option value="">اختر القالب</option>
          {templates.map((x) => (
            <option key={x.id} value={x.id}>
              {x.name} ({KIND_AR[x.kind]})
            </option>
          ))}
        </select>
      </Field>
      {manual ? (
        <div className="grid gap-3 sm:grid-cols-2">
          <Field label="الطالب" htmlFor="ct-st">
            <select id="ct-st" value={student} onChange={(e) => setStudent(e.target.value)} className={inputCls}>
              <option value="">اختر الطالب</option>
              {students.map((s) => (
                <option key={s.id} value={s.id}>
                  {s.name}
                </option>
              ))}
            </select>
          </Field>
          <Field label="سبب التكريم أو الإجازة" htmlFor="ct-why">
            <input id="ct-why" value={why} onChange={(e) => setWhy(e.target.value)} maxLength={2000} className={inputCls} />
          </Field>
          <div>
            <button type="button" className={btnPrimary} disabled={busy || !ready || !student || why.trim().length < 3} onClick={() => request(student, null, why)}>
              طلب الشهادة
            </button>
          </div>
        </div>
      ) : cands ? (
        cands.length ? (
          <ul className="divide-y divide-line rounded-xl border border-line text-sm">
            {cands.map((c) => (
              <li key={`${c.student_id}-${c.related_id}`} className="flex flex-wrap items-center justify-between gap-2 px-3 py-2">
                <span>
                  <b className="text-navy">{c.student}</b> · {c.related}
                  {c.grade ? <span className="text-ink-muted"> · {c.grade} ({c.score})</span> : null}
                </span>
                <button type="button" className={btnGhost} disabled={busy || !ready} onClick={() => request(c.student_id, c.related_id, null)}>
                  طلب الشهادة
                </button>
              </li>
            ))}
          </ul>
        ) : (
          <p className="text-sm text-ink-muted">لا مؤهَّلين في نطاقك لم تُطلب لهم هذه الشهادة.</p>
        )
      ) : null}
      {error ? <Notice kind="error">{error}</Notice> : done ? <Notice kind="success">{done}</Notice> : null}
    </div>
  );
}

/** توقيع الموقّع على الشهادة (خطوته في المحرك)، وبعد آخر توقيع يُطلب الإصدار من الخادم */
export function SignPanel({ certId, instance, step, version }: { certId: string; instance: string; step: number; version: number }) {
  const router = useRouter();
  const { busy, error, ready, run, setError } = useAction();
  const [note, setNote] = useState('');
  const act = (action: 'approve' | 'reject') => {
    if (action === 'reject' && note.trim().length < 3) return setError('اكتب سبب الرفض');
    void run(() => rpc<{ status: string }>('act_on_approval', { p_instance: instance, p_step_no: step, p_expected_version: version, p_action: action, p_comment: note }), {
      refresh: false,
      onOk: async (r) => {
        if (r.status === 'approved') {
          const e = await post(`/api/v1/certificates/${certId}/issue`);
          if (e) setError(e);
        }
        router.refresh();
      },
    });
  };
  return (
    <div className="space-y-3">
      <Field label="ملاحظة" htmlFor="sg-note" hint="إلزامية عند الرفض">
        <input id="sg-note" value={note} onChange={(e) => setNote(e.target.value)} maxLength={2000} className={`${inputCls} w-full`} />
      </Field>
      <div className="flex flex-wrap gap-2">
        <button type="button" className={btnPrimary} disabled={busy || !ready} onClick={() => act('approve')}>
          {busy ? '…' : 'توقيع الشهادة'}
        </button>
        <button type="button" className={btnDanger} disabled={busy || !ready} onClick={() => act('reject')}>
          رفض
        </button>
      </div>
      {error ? <Notice kind="error">{error}</Notice> : null}
    </div>
  );
}

export function IssueButton({ certId }: { certId: string }) {
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  return (
    <div className="space-y-2">
      <button
        type="button"
        className={btnPrimary}
        disabled={busy}
        onClick={async () => {
          setBusy(true);
          setError(await post(`/api/v1/certificates/${certId}/issue`));
          setBusy(false);
          router.refresh();
        }}
      >
        {busy ? 'جارٍ رسم الشهادة…' : 'إصدار الشهادة الآن'}
      </button>
      {error ? <Notice kind="error">{error}</Notice> : null}
    </div>
  );
}

export function RevokePanel({ certId, hidden }: { certId: string; hidden: boolean }) {
  const { busy, error, ready, run, setError } = useAction();
  const [reason, setReason] = useState('');
  return (
    <div className="space-y-3">
      <Field label="سبب الإلغاء" htmlFor="rv-reason" hint="الإلغاء نهائي ويظهر في صفحة التحقق؛ للتصحيح أصدر بديلة بعده">
        <input id="rv-reason" value={reason} onChange={(e) => setReason(e.target.value)} maxLength={2000} className={`${inputCls} w-full`} />
      </Field>
      <div className="flex flex-wrap gap-2">
        <button
          type="button"
          className={btnDanger}
          disabled={busy || !ready}
          onClick={() => (reason.trim().length < 3 ? setError('اكتب السبب') : confirm('إلغاء الشهادة نهائياً؟') && void run(() => rpc('revoke_certificate', { p_cert: certId, p_reason: reason })))}
        >
          إلغاء الشهادة
        </button>
        <button type="button" className={btnGhost} disabled={busy || !ready} onClick={() => run(() => rpc('set_certificate_name_hidden', { p_cert: certId, p_hidden: !hidden }))}>
          {hidden ? 'إظهار الاسم في صفحة التحقق' : 'إخفاء الاسم من صفحة التحقق'}
        </button>
      </div>
      {error ? <Notice kind="error">{error}</Notice> : null}
    </div>
  );
}
