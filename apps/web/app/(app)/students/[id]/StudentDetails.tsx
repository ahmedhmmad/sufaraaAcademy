'use client';

import { useState, type FormEvent } from 'react';
import { AHKAM, CURRICULUM, DELIVERY } from '@/lib/labels';
import { Badge, btnGhost, btnPrimary, Card, Field, inputCls, Notice } from '@/components/ui';
import { rpc, saveNationalIdChange } from '@/lib/client-api';
import { normalizePhone, PHONE_HINT } from '@/lib/phone';
import { formatQuarters, pagesToQuarters } from '@/lib/quarters';
import { useAction } from '@/lib/use-action';


export interface StudentDetailsData {
  full_name: string;
  gender: string;
  birth_date: string | null;
  national_id: string | null;
  /** محفوظ مشفراً (D82) */
  national_id_encrypted?: boolean;
  whatsapp: string | null;
  pii: boolean;
  curriculum: string | null;
  delivery_mode: string | null;
  memorized_juz: number | null;
  plan_quarters: number | null;
  plan_month: string | null;
  ahkam_courses: string[];
  /** D147: رقم ولي الأمر (كاملاً لمن يقرأ البيانات الشخصية)، وآخر 4 أرقام من الرقمين، وخطة الشهر السارية بالأرباع */
  guardian_phone?: string | null;
  whatsapp_last4?: string | null;
  guardian_phone_last4?: string | null;
  month_plan?: number | null;
  /** D148: للميلاد قيمة محفوظة؟ ونوع عمل الخطة، والمنجز منها هذا الشهر بالأرباع */
  birth_set?: boolean;
  plan_kind?: string | null;
  plan_done?: number;
}

// التسميات في lib/labels لتُقرأ من مكوّنات الخادم أيضاً
export { AHKAM, CURRICULUM, DELIVERY };

const monthLabel = (d: string | null) => (d ? new Date(`${d}T00:00:00Z`).toLocaleDateString('ar-EG', { month: 'long', year: 'numeric', timeZone: 'UTC' }) : null);

export function StudentDetailsCard({
  studentId,
  details,
  canManage,
  planDoneQuarters,
  placements,
  editHref,
}: {
  studentId: string;
  details: StudentDetailsData;
  canManage: boolean;
  /** D173: التعديل في الشاشة الموحَّدة (/students/[id]/edit) بدل النموذج القديم */
  editHref?: string;
  planDoneQuarters: number;
  placements: { circle: string; center: string; teacher: string | null }[];
}) {
  const { busy, error, ready, run } = useAction();
  const [editing, setEditing] = useState(false);
  const [localError, setLocalError] = useState<string | null>(null);

  async function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    setLocalError(null);
    const f = new FormData(e.currentTarget);
    const pagesRaw = String(f.get('plan_pages') ?? '').trim();
    const q = pagesRaw ? pagesToQuarters(pagesRaw) : null;
    if (pagesRaw && q === null) return setLocalError('عدد صفحات الخطة رقم موجب، الكسور مقبولة (مثل 10 أو 12.5)');
    const month = String(f.get('plan_month') ?? '');
    const juz = String(f.get('memorized_juz') ?? '').trim();
    const waRaw = String(f.get('whatsapp') ?? '').trim();
    const waN = normalizePhone(waRaw);
    if (!waN.ok) return setLocalError(`رقم الواتساب غير صالح: ${PHONE_HINT}`);
    const wa = waN.value ?? '';
    await run(
      async () => {
        const saved = await rpc('set_student_details', {
          p_student: studentId,
          p_full_name: String(f.get('full_name')),
          p_birth_date: String(f.get('birth_date') ?? '') || null,
          p_gender: String(f.get('gender')),
          p_national_id: null, // يُتجاهل في الخادم (D82)؛ التوقيع يشترطه
          // «المنهج» أُوقف (D128): البرنامج من تسجيل الحلقة؛ تُرسل القيمة القائمة كما هي
          p_curriculum: details.curriculum ?? '',
          p_delivery_mode: String(f.get('delivery_mode') ?? ''),
          p_memorized_juz: juz ? Number(juz) : null,
          p_whatsapp: details.pii || wa ? wa : null,
          p_plan_quarters: q,
          p_plan_month: month ? `${month}-01` : null,
          p_ahkam: f.getAll('ahkam').map(String),
        });
        if (!saved.ok) return saved;
        const nid = await saveNationalIdChange(studentId, String(f.get('national_id') ?? ''), details.pii, details.national_id);
        if (nid && !nid.ok) return nid;
        return saved;
      },
      { onOk: () => setEditing(false) },
    );
  }

  const planPages = details.plan_quarters != null ? formatQuarters(details.plan_quarters) : null;
  const row = (label: string, value: string | null | undefined) => (
    <div className="flex justify-between gap-3">
      <dt className="shrink-0 text-ink-muted">{label}</dt>
      <dd className="text-end font-bold">{value || '—'}</dd>
    </div>
  );

  return (
    <Card title="بيانات الطالب" action={editHref ? <a href={editHref} className={btnGhost}>تعديل البيانات</a> : canManage ? <button type="button" className={btnGhost} onClick={() => setEditing((v) => !v)}>{editing ? 'إغلاق' : 'تعديل البيانات'}</button> : undefined}>
      {editing ? (
        <form onSubmit={onSubmit} className="grid gap-3 sm:grid-cols-2" noValidate>
          <div className="sm:col-span-2">
            <Field label="اسم الطالب رباعي" htmlFor="sd-name">
              <input id="sd-name" name="full_name" required minLength={2} maxLength={120} defaultValue={details.full_name} className={inputCls} />
            </Field>
          </div>
          <Field label="تاريخ الميلاد" htmlFor="sd-birth">
            <input id="sd-birth" name="birth_date" type="date" defaultValue={details.birth_date ?? ''} className={inputCls} />
          </Field>
          <Field label="النوع" htmlFor="sd-gender">
            <select id="sd-gender" name="gender" defaultValue={details.gender} className={inputCls}>
              <option value="m">ذكر</option>
              <option value="f">أنثى</option>
            </select>
          </Field>
          <Field label="رقم الهوية" htmlFor="sd-id">
            <input id="sd-id" name="national_id" maxLength={30} dir="ltr" inputMode="numeric" defaultValue={details.pii ? (details.national_id ?? '') : ''} placeholder={!details.pii && details.national_id ? `الحالي: ${details.national_id} (اتركه فارغاً ليبقى)` : ''} className={inputCls} />
          </Field>
          <Field label="رقم الواتساب" htmlFor="sd-wa" hint="بصيغة دولية مثل +970599123456">
            <input id="sd-wa" name="whatsapp" dir="ltr" inputMode="tel" defaultValue={details.whatsapp ?? ''} placeholder="+970…" className={inputCls} />
          </Field>
          <Field label="طريقة الشرح" htmlFor="sd-del">
            <select id="sd-del" name="delivery_mode" defaultValue={details.delivery_mode ?? ''} className={inputCls}>
              <option value="">غير محددة</option>
              {Object.entries(DELIVERY).map(([k, v]) => (
                <option key={k} value={k}>
                  {v}
                </option>
              ))}
            </select>
          </Field>
          <Field label="عدد الأجزاء التي يحفظها" htmlFor="sd-juz">
            <input id="sd-juz" name="memorized_juz" type="number" min={0} max={30} defaultValue={details.memorized_juz ?? ''} className={inputCls} />
          </Field>
          <div className="rounded-xl border border-line bg-navy-50/50 p-3 sm:col-span-2">
            <div className="mb-2 text-sm font-bold text-primary-container">خطة الطالب الشهرية (الحالية)</div>
            <div className="grid gap-3 sm:grid-cols-2">
              <Field label="عدد الصفحات" htmlFor="sd-pages" hint="رقم موجب، الكسور مقبولة">
                <input id="sd-pages" name="plan_pages" dir="ltr" inputMode="decimal" defaultValue={details.plan_quarters != null ? String(details.plan_quarters / 4) : ''} className={inputCls} />
              </Field>
              <Field label="الشهر" htmlFor="sd-month">
                <input id="sd-month" name="plan_month" type="month" defaultValue={details.plan_month ? details.plan_month.slice(0, 7) : ''} className={inputCls} />
              </Field>
            </div>
          </div>
          <fieldset className="sm:col-span-2">
            <legend className="mb-2 text-sm font-bold text-primary-container">دورات الأحكام الحاصل عليها الطالب</legend>
            <div className="flex flex-wrap gap-2">
              {Object.entries(AHKAM).map(([k, v]) => (
                <label key={k} className="inline-flex cursor-pointer items-center gap-2 rounded-full border border-line bg-white px-3 py-1.5 text-sm has-[:checked]:border-gold has-[:checked]:bg-gold-50">
                  <input type="checkbox" name="ahkam" value={k} defaultChecked={details.ahkam_courses.includes(k)} className="h-4 w-4 accent-gold" />
                  {v}
                </label>
              ))}
            </div>
            <p className="mt-1 text-xs text-ink-muted">دون تحديد أي دورة تعني «لا شيء».</p>
          </fieldset>
          <div className="flex flex-wrap items-center gap-2 sm:col-span-2">
            <button type="submit" className={btnPrimary} disabled={busy || !ready}>
              {busy ? 'جارٍ الحفظ…' : 'حفظ البيانات'}
            </button>
            <button type="button" className={btnGhost} onClick={() => setEditing(false)}>
              إلغاء
            </button>
            {localError ? <Notice kind="error">{localError}</Notice> : null}
            {error ? <Notice kind="error">{error}</Notice> : null}
          </div>
        </form>
      ) : (
        <div className="space-y-4">
          <dl className="grid gap-x-8 gap-y-2 text-sm md:grid-cols-2">
            {row('اسم الطالب', details.full_name)}
            {row('النوع', details.gender === 'f' ? 'طالبة' : 'طالب')}
            {row('تاريخ الميلاد', details.pii ? details.birth_date : 'مخفي')}
            {row('رقم الهوية', details.national_id)}
            {row('رقم الواتساب', details.pii ? details.whatsapp : 'مخفي')}
            {row('طريقة الشرح', details.delivery_mode ? DELIVERY[details.delivery_mode] : null)}
            {row('عدد الأجزاء التي يحفظها', details.memorized_juz != null ? String(details.memorized_juz) : null)}
          </dl>
          <div className="rounded-xl border border-line bg-navy-50/50 p-3 text-sm">
            <div className="mb-1 font-bold text-primary-container">الخطة الشهرية الحالية</div>
            {planPages ? (
              <p>
                {planPages} في {monthLabel(details.plan_month) ?? 'الشهر غير محدد'}
                {details.plan_month ? (
                  <span className="ms-2 text-ink-muted">
                    · المنجز من الحفظ الجديد: <b className="text-primary-container">{formatQuarters(planDoneQuarters)}</b>
                  </span>
                ) : null}
              </p>
            ) : (
              <p className="text-ink-muted">لم تُحدَّد خطة بعد.</p>
            )}
          </div>
          <div>
            <div className="mb-1.5 text-sm font-bold text-primary-container">دورات الأحكام الحاصل عليها</div>
            {details.ahkam_courses.length ? (
              <div className="flex flex-wrap gap-1.5">
                {details.ahkam_courses.map((c) => (
                  <Badge key={c} tone="gold">
                    {AHKAM[c] ?? c}
                  </Badge>
                ))}
              </div>
            ) : (
              <p className="text-sm text-ink-muted">لا شيء</p>
            )}
          </div>
          <div>
            <div className="mb-1.5 text-sm font-bold text-primary-container">المحفظ والمركز والحلقة</div>
            {placements.length ? (
              <ul className="space-y-1 text-sm">
                {placements.map((p) => (
                  <li key={p.circle} className="flex flex-wrap justify-between gap-2">
                    <span className="font-bold">{p.circle}</span>
                    <span className="text-ink-muted">
                      {p.center} · {p.teacher ? `المحفظ: ${p.teacher}` : 'بلا معلم'}
                    </span>
                  </li>
                ))}
              </ul>
            ) : (
              <p className="text-sm text-ink-muted">غير مسجَّل في حلقة.</p>
            )}
          </div>
        </div>
      )}
    </Card>
  );
}
