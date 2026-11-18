'use client';

// تعديل بيانات العضو بتصميم Figma. يرسل كل الحقول دائماً: الدالة تكتب القيم الفارغة على الحقول غير المرسلة.
import { type FormEvent, type ReactNode, useState } from 'react';
import { JOB_ROLES } from '@/components/FigmaStaffNew';
import { rpc, saveNationalIdChange } from '@/lib/client-api';
import { normalizePhone, PHONE_HINT } from '@/lib/phone';
import { useAction } from '@/lib/use-action';

export interface StaffEditValues {
  full_name: string;
  phone: string | null;
  birth_date: string | null;
  whatsapp: string | null;
  national_id: string | null;
  /** national_id معروض كاملاً؟ إن كان مقنَّعاً لا يُعاد إرساله (الحقل يُترك فارغاً ليبقى الرقم المحفوظ) */
  national_id_full: boolean;
  marital_status: string | null;
  residence: string | null;
  qualification: string | null;
  specialization: string | null;
  work_start: string | null;
  work_end: string | null;
  annual_leave_days: number | null;
  used_leave_days: number | null;
  quran_memorized_parts: number | null;
  quran_mastered_parts: number | null;
  full_quran_mastered: boolean;
  quran_level_updated_at: string | null;
  quran_level_notes: string | null;
  tajweed_courses: { courseName: string; issuer: string | null }[];
  quran_ijazat: { title: string; sanad: string | null }[];
  job_roles: string[];
  ijaza: string | null;
  memorized: string | null;
  is_muthbit: boolean | null;
  monthly_reward: string | null;
}

const input = 'h-10 w-full rounded-xl border border-[#d6dbe5] bg-white px-3 text-xs text-ink focus:border-gold focus:outline-none';
const area = 'w-full rounded-xl border border-[#d6dbe5] bg-white p-3 text-xs text-ink focus:border-gold focus:outline-none';

function F({ title, children, wide = false }: { title: string; children: ReactNode; wide?: boolean }) {
  return (
    <label className={wide ? 'md:col-span-2' : ''}>
      <span className="mb-1.5 block text-[11px] font-bold text-navy">{title}</span>
      {children}
    </label>
  );
}

export function FigmaStaffEdit({ userId, values, canManage }: { userId: string; values: StaffEditValues; canManage: boolean }) {
  const { busy, error, done, ready, run } = useAction();
  const [editing, setEditing] = useState(false);
  if (!canManage) return null;
  if (!editing)
    return (
      <div className="flex flex-wrap items-center justify-between gap-3">
        <p className="text-xs text-ink-muted">{done ?? 'الاسم والجوال والهوية والبيانات المهنية والقرآنية والإجازات.'}</p>
        <button type="button" className="gold-button" onClick={() => setEditing(true)} disabled={!ready}>
          تعديل البيانات
        </button>
      </div>
    );

  const lines = (rows: { a: string; b: string | null }[]) => rows.map((r) => (r.b ? `${r.a} | ${r.b}` : r.a)).join('\n');

  return (
    <form
      className="space-y-4"
      noValidate
      onSubmit={(e: FormEvent<HTMLFormElement>) => {
        e.preventDefault();
        const f = new FormData(e.currentTarget);
        const v = (k: string) => String(f.get(k) ?? '').trim();
        const num = (k: string) => (v(k) ? Number(v(k)) : null);
        const parse = (text: string): [string, string | null][] =>
          text
            .split('\n')
            .map((l) => l.trim())
            .filter(Boolean)
            .map((l) => {
              const [a, b] = l.split('|').map((x) => x.trim());
              return [a ?? '', b || null];
            });
        void run(
          async () => {
            const phone = normalizePhone(v('phone'));
            if (!phone.ok) return { ok: false as const, code: 'validation_failed', message: `رقم الجوال غير صالح: ${PHONE_HINT}` };
            const whatsapp = normalizePhone(v('whatsapp'));
            if (!whatsapp.ok) return { ok: false as const, code: 'validation_failed', message: `رقم الواتساب غير صالح: ${PHONE_HINT}` };
            const saved = await rpc('set_staff_details', {
              p_user: userId,
              p_full_name: v('full_name'),
              p_phone: phone.value,
              p_birth_date: v('birth_date') || null,
              p_whatsapp: whatsapp.value,
              p_marital_status: v('marital_status') || null,
              p_residence: v('residence') || null,
              p_qualification: v('qualification') || null,
              p_specialization: v('specialization') || null,
              p_work_start: v('work_start') || null,
              p_work_end: v('work_end') || null,
              p_annual_leave_days: num('annual_leave_days'),
              p_used_leave_days: num('used_leave_days'),
              p_quran_memorized_parts: num('quran_memorized_parts'),
              p_quran_mastered_parts: num('quran_mastered_parts'),
              p_full_quran_mastered: f.get('full_quran_mastered') === 'on',
              p_quran_level_updated_at: v('quran_level_updated_at') || null,
              p_quran_level_notes: v('quran_level_notes') || null,
              p_tajweed_courses: parse(v('tajweed_courses')).map(([courseName, issuer]) => ({ courseName, issuer })),
              p_quran_ijazat: parse(v('quran_ijazat')).map(([title, sanad]) => ({ title, sanad })),
              p_job_roles: f.getAll('job_roles').map(String),
              p_ijaza: v('ijaza') || null,
              p_memorized: v('memorized') || null,
              p_is_muthbit: f.get('is_muthbit') === 'on',
              p_monthly_reward: v('monthly_reward') || null,
            });
            if (!saved.ok) return saved;
            // رقم الهوية مشفراً عبر خادم التطبيق (D82)
            const nid = await saveNationalIdChange(userId, v('national_id'), values.national_id_full, values.national_id);
            if (nid && !nid.ok) return nid;
            return saved;
          },
          { success: 'حُفظت البيانات', onOk: () => setEditing(false) },
        );
      }}
    >
      <div className="grid gap-3 md:grid-cols-2">
        <F title="الاسم الكامل" wide>
          <input name="full_name" defaultValue={values.full_name} required minLength={2} maxLength={120} className={input} />
        </F>
        <F title="رقم الجوال">
          <input name="phone" defaultValue={values.phone ?? ''} dir="ltr" className={input} />
        </F>
        <F title="رقم الواتساب">
          <input name="whatsapp" defaultValue={values.whatsapp ?? ''} dir="ltr" className={input} />
        </F>
        <F title="رقم الهوية">
          <input
            name="national_id"
            dir="ltr"
            maxLength={30}
            className={input}
            defaultValue={values.national_id_full ? (values.national_id ?? '') : ''}
            placeholder={!values.national_id_full && values.national_id ? `الحالي: ${values.national_id} (اتركه فارغاً ليبقى)` : ''}
          />
        </F>
        <F title="تاريخ الميلاد">
          <input name="birth_date" type="date" defaultValue={values.birth_date ?? ''} className={input} />
        </F>
        <F title="الحالة الاجتماعية">
          <select name="marital_status" defaultValue={values.marital_status ?? ''} className={input}>
            <option value="">غير محددة</option>
            <option value="single">أعزب</option>
            <option value="married">متزوج</option>
            <option value="other">أخرى</option>
          </select>
        </F>
        <F title="المدينة الحالية">
          <input name="residence" defaultValue={values.residence ?? ''} className={input} />
        </F>
        <F title="المؤهل العلمي">
          <input name="qualification" defaultValue={values.qualification ?? ''} className={input} />
        </F>
        <F title="التخصص">
          <input name="specialization" defaultValue={values.specialization ?? ''} className={input} />
        </F>
        <F title="بداية الدوام">
          <input name="work_start" type="time" defaultValue={values.work_start ?? ''} className={input} />
        </F>
        <F title="نهاية الدوام">
          <input name="work_end" type="time" defaultValue={values.work_end ?? ''} className={input} />
        </F>
        <F title="الإجازات المستحقة (أيام)">
          <input name="annual_leave_days" type="number" min={0} max={366} defaultValue={values.annual_leave_days ?? ''} className={input} />
        </F>
        <F title="الإجازات المستخدمة (أيام)">
          <input name="used_leave_days" type="number" min={0} max={366} defaultValue={values.used_leave_days ?? ''} className={input} />
        </F>
        <F title="الأجزاء المحفوظة">
          <input name="quran_memorized_parts" type="number" min={0} max={30} defaultValue={values.quran_memorized_parts ?? ''} className={input} />
        </F>
        <F title="الأجزاء المثبتة">
          <input name="quran_mastered_parts" type="number" min={0} max={30} defaultValue={values.quran_mastered_parts ?? ''} className={input} />
        </F>
        <F title="آخر تحديث للمستوى">
          <input name="quran_level_updated_at" type="date" defaultValue={values.quran_level_updated_at ?? ''} className={input} />
        </F>
        <label className="flex min-h-10 items-center gap-2 self-end rounded-xl border border-[#e6e9f0] bg-[#f9fafc] px-3 text-xs font-bold">
          <input type="checkbox" name="full_quran_mastered" defaultChecked={values.full_quran_mastered} /> مثبت للقرآن كاملاً
        </label>
        <F title="الدورات في الأحكام والتجويد (سطر لكل دورة: الدورة | الجهة)" wide>
          <textarea name="tajweed_courses" defaultValue={lines(values.tajweed_courses.map((c) => ({ a: c.courseName, b: c.issuer })))} className={area} rows={3} />
        </F>
        <F title="الإجازات القرآنية والسند (سطر لكل إجازة: الإجازة | السند)" wide>
          <textarea name="quran_ijazat" defaultValue={lines(values.quran_ijazat.map((c) => ({ a: c.title, b: c.sanad })))} className={area} rows={3} />
        </F>
        <F title="ملاحظات توثيق المستوى" wide>
          <textarea name="quran_level_notes" defaultValue={values.quran_level_notes ?? ''} className={area} rows={2} />
        </F>
        <F title="الإجازة (نص حر، من البيانات القديمة)" wide>
          <textarea name="ijaza" defaultValue={values.ijaza ?? ''} className={area} rows={2} />
        </F>
        <F title="الحفظ (نص حر، من البيانات القديمة)">
          <input name="memorized" defaultValue={values.memorized ?? ''} className={input} />
        </F>
        <F title="المكافأة الشهرية (نص حر، من البيانات القديمة)">
          <input name="monthly_reward" defaultValue={values.monthly_reward ?? ''} className={input} />
        </F>
        <label className="flex min-h-10 items-center gap-2 self-end rounded-xl border border-[#e6e9f0] bg-[#f9fafc] px-3 text-xs font-bold">
          <input type="checkbox" name="is_muthbit" defaultChecked={values.is_muthbit === true} /> مُتقن (مُثبِّت)
        </label>
        <div className="md:col-span-2">
          <span className="mb-2 block text-[11px] font-bold text-navy">الأدوار الوظيفية (وصف للعمل، لا تمنح صلاحيات)</span>
          <div className="grid gap-2 sm:grid-cols-2 lg:grid-cols-3">
            {JOB_ROLES.map(([value, label]) => (
              <label className="flex min-h-10 items-center gap-2 rounded-xl border border-[#e6e9f0] bg-[#f9fafc] px-3 text-[11px]" key={value}>
                <input type="checkbox" name="job_roles" value={value} defaultChecked={values.job_roles.includes(value)} /> {label}
              </label>
            ))}
          </div>
        </div>
      </div>
      {error ? <p role="alert" className="rounded-xl border border-[#efb9b9] bg-[#fff0f0] p-3 text-[11px] font-bold text-[#b91c1c]">{error}</p> : null}
      <div className="flex gap-2">
        <button type="submit" className="gold-button" disabled={busy || !ready}>
          {busy ? 'جارٍ الحفظ…' : 'حفظ'}
        </button>
        <button type="button" className="secondary-button" onClick={() => setEditing(false)}>
          إلغاء
        </button>
      </div>
    </form>
  );
}
