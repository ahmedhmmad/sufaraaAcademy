'use client';

import { useRouter } from 'next/navigation';
import { useState } from 'react';
import { btnDanger, btnGhost, btnPrimary, Field, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';
import { groupCertificates } from '@/lib/cert-groups';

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

interface Template { id: string; name: string; kind: string; title: string; body?: string }

/** معاينة نص القالب: المتغيرات بين قوسين تُملأ من بيانات الطالب عند الإصدار */
function BodyPreview({ title, body }: { title: string; body?: string }) {
  if (!body) return null;
  return (
    <div className="rounded-xl border border-line bg-gold-soft p-3 text-sm leading-7">
      <p className="mb-1 font-bold text-navy">{title}</p>
      <p className="text-ink">{body}</p>
      <p className="mt-1 text-xs text-ink-muted">ما بين القوسين {'{ }'} يُملأ من بيانات الطالب عند الإصدار.</p>
    </div>
  );
}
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
    run(() => rpc<{ id: string }>('request_certificate', { p_template: tpl, p_student: student_id, p_related: related, p_justification: justification }), {
      success: 'أُرسل الطلب',
      onOk: () => {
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
      {t ? <BodyPreview title={t.title} body={t.body} /> : null}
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
                  {c.grade ? <span className="text-ink-muted"> · {c.grade}{c.score == null ? '' : ` (${c.score})`}</span> : null}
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

export interface Pending { id: string; serial: string; student: string; title: string; center: string; center_id?: string; related: string | null; grade: string | null; score: string | null; requested_by: string | null; exam_id: string | null; committee?: { user_id: string; name: string; has_signature: boolean }[] }
export interface Signer { id: string; name: string; title: string; has_signature: boolean }

/** موافقة الإدارة: فردياً أو جماعياً (مركز، حلقة، دورة)، واختيار التوقيعات والمعاينة قبل الإصدار (D93) */
export function ApprovalBox({ pending, signatories, templates = [], initialCenter = '' }: { /** من «بانتظار إجرائي»: شهادات هذا المركز محددة كلها (D306) */ initialCenter?: string; pending: Pending[]; signatories: Signer[]; templates?: Template[] }) {
  const [bulkTpl, setBulkTpl] = useState('');
  const router = useRouter();
  const { busy, error, done, ready, run, setError } = useAction();
  const [chosenCenter, setCenter] = useState(initialCenter);
  const [related, setRelated] = useState('');
  const [picked, setPicked] = useState<string[]>(() => (initialCenter ? pending.filter((p) => p.center === initialCenter).map((p) => p.id) : []));
  const [sigs, setSigs] = useState<string[]>([]);
  const [sup, setSup] = useState(true);
  const [teacher, setTeacher] = useState(true);
  // أعضاء اللجنة: كلهم مختارون افتراضياً، ويُستثنى من يُلغى تحديده (spec/108)
  const [noCommittee, setNoCommittee] = useState<string[]>([]);
  const [note, setNote] = useState('');
  const [progress, setProgress] = useState('');
  const centers = [...new Set(pending.map((p) => p.center))];
  // بعد اعتماد شهادات المركز كلها يخرج من القائمة، فتُعرض البقية
  const center = centers.includes(chosenCenter) ? chosenCenter : '';
  const relateds = [...new Set(pending.filter((p) => !center || p.center === center).map((p) => p.related ?? ''))].filter(Boolean);
  const shown = pending.filter((p) => (!center || p.center === center) && (!related || p.related === related));
  const toggle = (list: string[], v: string) => (list.includes(v) ? list.filter((x) => x !== v) : [...list, v]);
  const selected = picked.filter((id) => shown.some((p) => p.id === id));
  const members = [...new Map(shown.flatMap((p) => p.committee ?? []).map((m) => [m.user_id, m])).values()].sort((a, b) => a.name.localeCompare(b.name, 'ar'));
  const committee = members.map((m) => m.user_id).filter((id) => !noCommittee.includes(id));
  const signQuery = `?signatories=${sigs.join(',')}&supervisor=${sup ? 1 : 0}&teacher=${teacher ? 1 : 0}&committee=${committee.join(',')}`;

  const approve = () =>
    run(() => rpc<{ id: string }[]>('approve_certificates', { p_certs: selected, p_signatories: sigs, p_supervisor: sup, p_teacher: teacher, p_committee: committee }), {
      refresh: false,
      onOk: async (rows) => {
        let failed = 0;
        for (const [i, r] of rows.entries()) {
          setProgress(`جارٍ إصدار ${i + 1} من ${rows.length}`);
          if (await post(`/api/v1/certificates/${r.id}/issue`)) failed += 1;
        }
        setProgress('');
        setPicked([]);
        if (failed) setError(`تعذّر إصدار ${failed}؛ أعد المحاولة من صفحة كل شهادة`);
        router.refresh();
      },
    });

  if (!pending.length) return <p className="text-sm text-ink-muted">لا طلبات بانتظار الموافقة.</p>;
  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-end gap-3">
        <Field label="المركز" htmlFor="ap-center">
          <select id="ap-center" value={center} className={inputCls} onChange={(e) => { setCenter(e.target.value); setRelated(''); }}>
            <option value="">كل المراكز</option>
            {centers.map((c) => <option key={c} value={c}>{c}</option>)}
          </select>
        </Field>
        <Field label="الاختبار أو الدورة" htmlFor="ap-related">
          <select id="ap-related" value={related} className={inputCls} onChange={(e) => setRelated(e.target.value)}>
            <option value="">الكل</option>
            {relateds.map((c) => <option key={c} value={c}>{c}</option>)}
          </select>
        </Field>
        <button type="button" className={btnGhost} onClick={() => setPicked(selected.length === shown.length ? [] : shown.map((p) => p.id))}>
          {selected.length === shown.length ? 'إلغاء التحديد' : `تحديد الكل (${shown.length})`}
        </button>
      </div>
      {groupCertificates(shown).map((g) => (
      <div key={g.key} className="rounded-xl border border-line">
        <div className="flex flex-wrap items-center justify-between gap-2 border-b border-line bg-navy-50 px-3 py-2 text-sm">
          <b className="text-navy">{g.title} ({g.items.length})</b>
          <button
            type="button"
            className={btnGhost}
            onClick={() => {
              const ids = g.items.map((p) => p.id);
              setPicked(ids.every((id) => picked.includes(id)) ? picked.filter((id) => !ids.includes(id)) : [...new Set([...picked, ...ids])]);
            }}
          >
            تحديد المجموعة
          </button>
        </div>
      <ul className="divide-y divide-line text-sm">
        {g.items.map((p) => (
          <li key={p.id} className="flex flex-wrap items-center gap-3 px-3 py-2">
            <input type="checkbox" checked={picked.includes(p.id)} onChange={() => setPicked(toggle(picked, p.id))} aria-label={p.student} />
            <span className="flex-1">
              <b className="text-navy">{p.student}</b> · {p.title} · {p.center}
              {p.related ? ` · ${p.related}` : ''}
              {p.grade ? <span className="text-ink-muted"> · {p.grade}{p.score == null ? '' : ` (${p.score})`}</span> : null}
              {p.requested_by ? <span className="text-ink-muted"> · طلبها {p.requested_by}</span> : null}
            </span>
            <a href={`/api/v1/certificates/${p.id}/preview${signQuery}`} target="_blank" rel="noreferrer" className="text-xs font-bold text-gold-700 hover:underline">معاينة</a>
          </li>
        ))}
      </ul>
      </div>
      ))}
      {templates.length ? (
        <div className="space-y-2 rounded-xl border border-line p-3 text-sm">
          <div className="flex flex-wrap items-end gap-2">
            <Field label="تغيير قالب المحدد" htmlFor="ap-tpl">
              <select id="ap-tpl" value={bulkTpl} className={inputCls} onChange={(e) => setBulkTpl(e.target.value)}>
                <option value="">اختر القالب</option>
                {templates.map((t) => <option key={t.id} value={t.id}>{t.name} · {t.title}</option>)}
              </select>
            </Field>
            <button
              type="button"
              className={btnGhost}
              disabled={busy || !ready || !bulkTpl || !selected.length}
              onClick={() => run(() => rpc('change_certificate_template', { p_certs: selected, p_template: bulkTpl }), { success: `تغيّر قالب ${selected.length} شهادة` })}
            >
              تطبيق على المحدد ({selected.length})
            </button>
          </div>
          {bulkTpl ? <BodyPreview title={templates.find((t) => t.id === bulkTpl)?.title ?? ''} body={templates.find((t) => t.id === bulkTpl)?.body} /> : null}
        </div>
      ) : null}
      <fieldset className="rounded-xl border border-line p-3 text-sm">
        <legend className="px-1 font-bold text-navy">من يظهر توقيعه</legend>
        {members.length ? (
          <div className="mb-3">
            <p className="mb-1 font-bold text-navy">أعضاء لجنة الاختبار (بعد المعلم)</p>
            <div className="flex flex-wrap gap-4">
              {members.map((m) => (
                <label key={m.user_id} className="flex items-center gap-1.5">
                  <input type="checkbox" checked={!noCommittee.includes(m.user_id)} onChange={() => setNoCommittee(toggle(noCommittee, m.user_id))} />
                  {m.name}{m.has_signature ? '' : ' · بلا صورة توقيع'}
                </label>
              ))}
            </div>
          </div>
        ) : null}
        <div className="flex flex-wrap gap-4">
          {signatories.map((s) => (
            <label key={s.id} className="flex items-center gap-1.5">
              <input type="checkbox" checked={sigs.includes(s.id)} onChange={() => setSigs(toggle(sigs, s.id))} />
              {s.name} ({s.title}){s.has_signature ? '' : ' · بلا صورة توقيع'}
            </label>
          ))}
          <label className="flex items-center gap-1.5"><input type="checkbox" checked={sup} onChange={() => setSup(!sup)} /> مشرف المركز</label>
          <label className="flex items-center gap-1.5"><input type="checkbox" checked={teacher} onChange={() => setTeacher(!teacher)} /> المعلم</label>
        </div>
        <p className="mt-2 text-xs text-ink-muted">مشرف المركز والمعلم يظهران إن كانا مسجَّلين موقّعين في إعدادات الشهادات. وترتيب شهادة الدورة: المعلم، ثم أعضاء اللجنة، ثم مشرف الدورات، ثم مشرف المركز، ثم مدير الأكاديمية، ثم المشرف العام. تثبت التوقيعات بعد الإصدار.</p>
      </fieldset>
      <div className="flex flex-wrap items-end gap-2">
        <button type="button" className={btnPrimary} disabled={busy || !ready || !selected.length} onClick={approve}>
          {progress || `موافقة وإصدار (${selected.length})`}
        </button>
        <input value={note} onChange={(e) => setNote(e.target.value)} maxLength={500} placeholder="سبب الرفض" aria-label="سبب الرفض" className={`${inputCls} w-56`} />
        <button
          type="button"
          className={btnDanger}
          disabled={busy || !ready || !selected.length}
          onClick={() => (note.trim().length < 3 ? setError('اكتب سبب الرفض') : void run(() => rpc('reject_certificates', { p_certs: selected, p_note: note }), { success: 'رُفضت الطلبات' }))}
        >
          رفض
        </button>
      </div>
      {error ? <Notice kind="error">{error}</Notice> : done ? <Notice kind="success">{done}</Notice> : null}
    </div>
  );
}

export interface CenterPending { id: string; serial: string; student: string; center: string; exam_id: string; exam: string | null; program: string | null }

/** المستوى الأول: مشرف المركز يعتمد كشف الناجحين (لكل اختبار)، أو يرفض طالباً بسبب فيعود إلى برنامجه ليعيد الاختبار */
export function CenterApprovalBox({ pending }: { pending: CenterPending[] }) {
  const { busy, error, done, ready, run, setError } = useAction();
  const [notes, setNotes] = useState<Record<string, string>>({});
  const groups = groupCertificates(pending.map((p) => ({ ...p, related: p.exam })));
  if (!pending.length) return <p className="text-sm text-ink-muted">لا كشوف بانتظار اعتماد المركز.</p>;
  return (
    <div className="space-y-5">
      {groups.map(({ key, title, items }) => (
        <div key={key} className="rounded-xl border border-line">
          <div className="flex flex-wrap items-center justify-between gap-2 border-b border-line bg-navy-50 px-3 py-2">
            <b className="text-navy">{title} ({items.length} ناجح)</b>
            <button
              type="button"
              className={btnPrimary}
              disabled={busy || !ready}
              onClick={() => confirm(`اعتماد ${items.length} ناجح وإرسال الكشف إلى الإدارة؟`) && void run(() => rpc('center_approve_certificates', { p_certs: items.map((i) => i.id) }), { success: 'اعتُمد الكشف وأُرسل إلى الإدارة' })}
            >
              اعتماد الكل
            </button>
          </div>
          <ul className="divide-y divide-line text-sm">
            {items.map((p) => (
              <li key={p.id} className="flex flex-wrap items-center gap-2 px-3 py-2">
                <b className="flex-1 text-navy">{p.student}</b>
                <a href={`/api/v1/certificates/${p.id}/preview`} target="_blank" rel="noreferrer" className="text-xs font-bold text-gold-700 hover:underline">معاينة</a>
                <input
                  value={notes[p.id] ?? ''}
                  onChange={(e) => setNotes({ ...notes, [p.id]: e.target.value })}
                  maxLength={500}
                  placeholder="سبب الرفض"
                  aria-label={`سبب رفض ${p.student}`}
                  className={`${inputCls} w-56`}
                />
                <button
                  type="button"
                  className={btnDanger}
                  disabled={busy || !ready}
                  onClick={() =>
                    (notes[p.id] ?? '').trim().length < 3
                      ? setError('اكتب سبب الرفض')
                      : void run(() => rpc('center_reject_certificates', { p_certs: [p.id], p_note: notes[p.id] }), {
                          success: 'رُفض وعاد الطالب إلى برنامجه ليعيد الاختبار',
                          onOk: () => setNotes(({ [p.id]: _drop, ...rest }) => rest),
                        })
                  }
                >
                  رفض
                </button>
              </li>
            ))}
          </ul>
        </div>
      ))}
      {error ? <Notice kind="error">{error}</Notice> : done ? <Notice kind="success">{done}</Notice> : null}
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

/** تغيير قالب الشهادة (spec/108): قبل الإصدار يُستبدل القالب، وبعده تُعاد بسبب مكتوب بالرقم والرمز والتاريخ نفسها */
export function TemplateChange({ certId, issued, templates }: { certId: string; issued: boolean; templates: { id: string; name: string; title: string; body?: string; current: boolean }[] }) {
  const router = useRouter();
  const { busy, error, done, ready, run, setError } = useAction();
  const [tpl, setTpl] = useState(templates.find((t) => t.current)?.id ?? templates[0]?.id ?? '');
  const [reason, setReason] = useState('');
  const [working, setWorking] = useState(false);
  if (!templates.length) return <p className="text-sm text-ink-muted">لا قوالب نشطة من هذا النوع.</p>;
  return (
    <div className="space-y-3">
      <Field label="القالب" htmlFor="tc-tpl" hint={issued ? 'تُرسم الشهادة من جديد بالقالب المختار، ويبقى رقمها ورمز التحقق وتاريخها وموقّعوها؛ والملف السابق يبقى قابلاً للتحقق نسخةً سابقة' : 'يُطبَّق عند إصدارها؛ ويمكن اختيار القالب الحالي لتطبيق آخر تعديل عليه'}>
        <select id="tc-tpl" value={tpl} className={inputCls} onChange={(e) => setTpl(e.target.value)}>
          {templates.map((t) => <option key={t.id} value={t.id}>{t.name} · {t.title}{t.current ? ' (الحالي)' : ''}</option>)}
        </select>
      </Field>
      {templates.find((t) => t.id === tpl) ? <BodyPreview title={templates.find((t) => t.id === tpl)!.title} body={templates.find((t) => t.id === tpl)!.body} /> : null}
      {issued ? (
        <Field label="سبب إعادة الإصدار" htmlFor="tc-reason">
          <input id="tc-reason" value={reason} onChange={(e) => setReason(e.target.value)} maxLength={500} className={`${inputCls} w-full`} />
        </Field>
      ) : null}
      <button
        type="button"
        className={btnPrimary}
        disabled={busy || working || !ready || !tpl}
        onClick={async () => {
          if (!issued) return void run(() => rpc('change_certificate_template', { p_certs: [certId], p_template: tpl }), { success: 'تغيّر قالب الشهادة' });
          if (reason.trim().length < 3) return setError('اكتب سبب إعادة الإصدار');
          if (!confirm('إعادة إصدار الشهادة بالقالب المختار؟')) return;
          setWorking(true);
          const err = await post(`/api/v1/certificates/${certId}/reissue`, { headers: { 'content-type': 'application/json' }, body: JSON.stringify({ template: tpl, reason }) });
          setWorking(false);
          if (err) setError(err);
          router.refresh();
        }}
      >
        {working ? 'جارٍ رسم الشهادة…' : issued ? 'إعادة الإصدار بهذا القالب' : 'تغيير القالب'}
      </button>
      {error ? <Notice kind="error">{error}</Notice> : done ? <Notice kind="success">{done}</Notice> : null}
    </div>
  );
}

export interface Rerequestable { id: string; serial: string; student: string; center: string; exam: string | null; program: string | null; grade: string | null; note: string | null }

/** ما رفضته الإدارة: تبقى النتيجة، ويعيد مشرف المركز طلب الشهادة فتذهب إلى الإدارة مباشرة */
export function RerequestBox({ items }: { items: Rerequestable[] }) {
  const { busy, error, done, ready, run } = useAction();
  const [picked, setPicked] = useState<string[]>([]);
  if (!items.length) return <p className="text-sm text-ink-muted">لا شهادات مرفوضة من الإدارة بانتظار إعادة الطلب.</p>;
  const toggle = (id: string) => setPicked((p) => (p.includes(id) ? p.filter((x) => x !== id) : [...p, id]));
  return (
    <div className="space-y-3">
      <ul className="divide-y divide-line rounded-xl border border-line text-sm">
        {items.map((p) => (
          <li key={p.id} className="flex flex-wrap items-center gap-3 px-3 py-2">
            <input type="checkbox" checked={picked.includes(p.id)} onChange={() => toggle(p.id)} aria-label={p.student} />
            <span className="flex-1">
              <b className="text-navy">{p.student}</b> · {p.program ?? p.exam ?? ''} · {p.center}
              {p.grade ? <span className="text-ink-muted"> · {p.grade}</span> : null}
              {p.note ? <span className="text-bad-fg"> · سبب الرفض: {p.note}</span> : null}
            </span>
          </li>
        ))}
      </ul>
      <div className="flex flex-wrap gap-2">
        <button type="button" className={btnGhost} onClick={() => setPicked(picked.length === items.length ? [] : items.map((i) => i.id))}>
          {picked.length === items.length ? 'إلغاء التحديد' : `تحديد الكل (${items.length})`}
        </button>
        <button
          type="button"
          className={btnPrimary}
          disabled={busy || !ready || !picked.length}
          onClick={() => run(() => rpc('rerequest_certificates', { p_certs: picked }), { success: 'أُعيد طلب الشهادات وأُرسلت إلى الإدارة', onOk: () => setPicked([]) })}
        >
          إعادة طلب الشهادة ({picked.length})
        </button>
      </div>
      {error ? <Notice kind="error">{error}</Notice> : done ? <Notice kind="success">{done}</Notice> : null}
    </div>
  );
}
