'use client';

import { useRouter } from 'next/navigation';
import { useState } from 'react';
import { btnGhost, btnPrimary, Field, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { CERT_KIND } from '@/lib/labels';
import { useAction } from '@/lib/use-action';

export interface Signatory { id: string; user_id: string; name: string; title: string; active: boolean; has_signature: boolean }
export interface Template { id: string; name: string; kind: string; title: string; body: string; signatory_ids: string[]; active: boolean; version: number }

const DEFAULT_BODY: Record<string, string> = {
  course_completion: 'تشهد أكاديمية سفراء القرآن بأن {student_word} {student} و{born} في {birth_place} قد {completed} دورة {course} في {center} وقد {passed} اختبار لجنة مختصة ثم {got} على تقدير {grade}.',
  khatm: 'تشهد أكاديمية سفراء القرآن بأن {student} قد أتمّ حفظ كتاب الله كاملاً، واجتاز اختبار الختم بتقدير {grade}، جعله الله من أهل القرآن.',
  juz_pass: 'تشهد أكاديمية سفراء القرآن بأن {student} قد اجتاز اختبار الجزء {juz} بتقدير {grade}، بارك الله فيه.',
  honor: 'تكرّم أكاديمية سفراء القرآن {student} {reason}، مع خالص الدعاء بالتوفيق.',
  ijazah: 'تجيز أكاديمية سفراء القرآن {student} {reason}، والله ولي التوفيق.',
};

export function TemplateEditor({ initial, signatories }: { initial?: Template; signatories: Signatory[] }) {
  const router = useRouter();
  const { busy, error, done, ready, run } = useAction();
  const [kind, setKind] = useState(initial?.kind ?? 'course_completion');
  const [body, setBody] = useState(initial?.body ?? DEFAULT_BODY.course_completion!);
  const [sigs, setSigs] = useState<string[]>(initial?.signatory_ids ?? []);
  return (
    <form
      className="space-y-3"
      onSubmit={(e) => {
        e.preventDefault();
        const f = new FormData(e.currentTarget);
        void run(
          () =>
            rpc('save_certificate_template', {
              p_id: initial?.id ?? null,
              p_name: String(f.get('name')),
              p_kind: kind,
              p_title: String(f.get('title')),
              p_body: body,
              p_signatories: sigs,
              p_active: f.get('active') === 'on',
            }),
          { success: 'حُفظ القالب', onOk: () => router.refresh() },
        );
      }}
    >
      <div className="grid gap-3 sm:grid-cols-3">
        <Field label="اسم القالب" htmlFor={`t-name-${initial?.id ?? 'n'}`}>
          <input id={`t-name-${initial?.id ?? 'n'}`} name="name" required minLength={2} defaultValue={initial?.name ?? ''} className={inputCls} />
        </Field>
        <Field label="النوع" htmlFor={`t-kind-${initial?.id ?? 'n'}`}>
          <select
            id={`t-kind-${initial?.id ?? 'n'}`}
            value={kind}
            disabled={!!initial}
            onChange={(e) => {
              setKind(e.target.value);
              if (!initial) setBody(DEFAULT_BODY[e.target.value] ?? '');
            }}
            className={inputCls}
          >
            {Object.entries(CERT_KIND).map(([k, v]) => (
              <option key={k} value={k}>
                {v}
              </option>
            ))}
          </select>
        </Field>
        <Field label="العنوان على الشهادة" htmlFor={`t-title-${initial?.id ?? 'n'}`}>
          <input id={`t-title-${initial?.id ?? 'n'}`} name="title" required minLength={2} defaultValue={initial?.title ?? 'شهادة'} className={inputCls} />
        </Field>
      </div>
      <Field label="نص الشهادة" htmlFor={`t-body-${initial?.id ?? 'n'}`} hint="المتغيرات: {student} {course} {exam} {juz} {grade} {score} {center} {date} {reason} {birth_place}، وحسب جنس الطالب: {student_word} {born} {completed} {passed} {got}">
        <textarea id={`t-body-${initial?.id ?? 'n'}`} value={body} onChange={(e) => setBody(e.target.value)} rows={3} maxLength={2000} className={`${inputCls} h-auto w-full py-2`} />
      </Field>
      <div className="text-sm">
        <span className="text-gold-700">الموقّعون بالترتيب:</span>
        <div className="mt-1 flex flex-wrap gap-3">
          {signatories.map((s) => (
            <label key={s.id} className="flex items-center gap-1">
              <input type="checkbox" checked={sigs.includes(s.id)} onChange={(e) => setSigs((x) => (e.target.checked ? [...x, s.id] : x.filter((y) => y !== s.id)))} />
              {s.name} ({s.title}){sigs.includes(s.id) ? <b className="text-navy"> #{sigs.indexOf(s.id) + 1}</b> : null}
            </label>
          ))}
          {signatories.length === 0 ? <span className="text-ink-muted">أضف موقّعين أولاً (أو اترك القالب بلا توقيع)</span> : null}
        </div>
      </div>
      <label className="flex items-center gap-2 text-sm font-bold">
        <input type="checkbox" name="active" defaultChecked={initial?.active ?? true} /> القالب نشط
      </label>
      <button type="submit" className={btnPrimary} disabled={busy || !ready}>
        حفظ القالب
      </button>
      {initial ? <span className="ms-3 text-xs text-ink-muted">الإصدار {initial.version}؛ التعديل لا يغيّر الشهادات الصادرة</span> : null}
      {error ? <Notice kind="error">{error}</Notice> : done ? <Notice kind="success">{done}</Notice> : null}
    </form>
  );
}

export function SignatoriesEditor({ signatories, staff }: { signatories: Signatory[]; staff: { id: string; full_name: string }[] }) {
  const { busy, error, ready, run } = useAction();
  const [user, setUser] = useState('');
  const [title, setTitle] = useState('');
  return (
    <div className="space-y-3">
      <ul className="divide-y divide-line rounded-xl border border-line text-sm">
        {signatories.map((s) => (
          <li key={s.id} className="flex flex-wrap items-center justify-between gap-2 px-3 py-2">
            <span>
              <b className={s.active ? 'text-navy' : 'text-ink-muted line-through'}>{s.name}</b> · {s.title} ·{' '}
              {s.has_signature ? <span className="text-ok-fg">له توقيع</span> : <span className="text-gold-700">لم يرفع توقيعه بعد (من «توقيعي» في صفحة حسابه)</span>}
            </span>
            <span className="flex flex-wrap items-center gap-2">
              <button type="button" className={btnGhost} disabled={busy || !ready} onClick={() => run(() => rpc('save_signatory', { p_user: s.user_id, p_title: s.title, p_active: !s.active }))}>
                {s.active ? 'إيقاف' : 'تفعيل'}
              </button>
            </span>
          </li>
        ))}
      </ul>
      <div className="flex flex-wrap items-end gap-2">
        <Field label="موقّع جديد" htmlFor="sg-user">
          <select id="sg-user" value={user} onChange={(e) => setUser(e.target.value)} className={inputCls}>
            <option value="">اختر من الطاقم</option>
            {staff.map((p) => (
              <option key={p.id} value={p.id}>
                {p.full_name}
              </option>
            ))}
          </select>
        </Field>
        <Field label="الصفة على الشهادة" htmlFor="sg-title">
          <input id="sg-title" value={title} onChange={(e) => setTitle(e.target.value)} placeholder="مدير الأكاديمية" className={inputCls} />
        </Field>
        <button type="button" className={btnPrimary} disabled={busy || !ready || !user || title.trim().length < 2} onClick={() => run(() => rpc('save_signatory', { p_user: user, p_title: title }))}>
          إضافة
        </button>
      </div>
      <p className="text-xs text-ink-muted">صورة التوقيع PNG بخلفية شفافة (حتى 2 م.ب). تُحفظ على الخادم ولا يمكن عرضها أو تنزيلها من أي حساب.</p>
      {error ? <Notice kind="error">{error}</Notice> : null}
    </div>
  );
}

export interface SignatureRow { user_id: string; name: string; legacy: boolean; uploaded_at: string; disabled: boolean; disabled_reason: string | null; active_account: boolean }

/** تواقيع الموظفين (D126): الحالة والإيقاف الطارئ فقط؛ الصورة لا يراها إلا صاحبها */
export function SignaturesOverview({ rows }: { rows: SignatureRow[] }) {
  const { busy, error, done, ready, run } = useAction();
  if (!rows.length) return <p className="text-sm text-ink-muted">لم يرفع أحد توقيعه بعد.</p>;
  return (
    <div className="space-y-2">
      <ul className="divide-y divide-line rounded-xl border border-line text-sm">
        {rows.map((r) => (
          <li key={r.user_id} className="flex flex-wrap items-center justify-between gap-2 px-3 py-2">
            <span>
              <b className="text-navy">{r.name}</b> ·{' '}
              {r.disabled ? <span className="text-bad-fg">موقوف: {r.disabled_reason}</span> : !r.active_account ? <span className="text-ink-muted">الحساب معطَّل (لا يُستعمل)</span> : <span className="text-ok-fg">صالح</span>}
              {r.legacy ? <span className="text-ink-muted"> · رفعته الإدارة سابقاً</span> : null}
            </span>
            {!r.disabled ? (
              <button type="button" className={btnGhost} disabled={busy || !ready}
                onClick={() => { const why = window.prompt(`سبب إيقاف توقيع ${r.name} (يُبلَّغ به):`); if (why) void run(() => rpc('disable_signature', { p_user: r.user_id, p_reason: why }), { success: 'أُوقف التوقيع' }); }}>
                إيقاف التوقيع
              </button>
            ) : null}
          </li>
        ))}
      </ul>
      {error ? <Notice kind="error">{error}</Notice> : done ? <Notice kind="success">{done}</Notice> : null}
    </div>
  );
}
