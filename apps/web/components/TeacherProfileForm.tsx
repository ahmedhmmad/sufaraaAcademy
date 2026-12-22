'use client';

// D277: «بياناتي» للمعلم: حقوله الشخصية والعلمية (لا الإدارية)، والسيرة الذاتية اختيارية. الخطأ يظهر تحت حقله وفي ملخص أعلى الزر.
import { type FormEvent, type ReactNode, useRef, useState } from 'react';
import { useRouter } from 'next/navigation';
import { buttonClass, inputClass } from '@/components/AuthShell';
import { rpc } from '@/lib/client-api';
import { CV_ACCEPT, cvProblem } from '@/lib/cv-file';
import { checkTeacherProfile, FIELD_TITLE, type ProfileErrors, type ProfileField, savedPhonePreview } from '@/lib/teacher-profile';
import { useHydrated } from '@/components/useHydrated';

export interface TeacherProfileValues {
  full_name: string;
  phone: string | null;
  whatsapp: string | null;
  national_id: string | null;
  birth_date: string | null;
  marital_status: string | null;
  residence: string | null;
  qualification: string | null;
  specialization: string | null;
  quran_memorized_parts: number | null;
  quran_mastered_parts: number | null;
  full_quran_mastered: boolean;
  tajweed_courses: { courseName: string; issuer: string | null }[];
  quran_ijazat: { title: string; sanad: string | null }[];
  cv_name: string | null;
}

const NO_REPLY = 'لم يصل رد من الخادم. ما كتبته باقٍ في الصفحة: تحقق من اتصال الإنترنت ثم أعد المحاولة';
const today = () => new Intl.DateTimeFormat('en-CA').format(new Date());
const display = (phone: string | null) => (phone?.startsWith('+') ? `00${phone.slice(1)}` : (phone ?? ''));
const lines = (rows: [string, string | null][]) => rows.map(([a, b]) => (b ? `${a} | ${b}` : a)).join('\n');

function Field({ name, required = false, hint, error, wide = false, children }: { name: ProfileField; required?: boolean; hint?: string | null; error?: string; wide?: boolean; children: ReactNode }) {
  return (
    <div className={wide ? 'sm:col-span-2' : ''}>
      <label htmlFor={`tp-${name}`} className="mb-1.5 block text-sm font-bold text-navy">
        {FIELD_TITLE[name]} {required ? <span className="text-bad-fg">(مطلوب)</span> : null}
      </label>
      {children}
      {error ? <p id={`tp-${name}-error`} className="mt-1.5 text-sm font-bold text-bad-fg">{error}</p> : hint ? <p className="mt-1.5 text-xs text-ink-muted">{hint}</p> : null}
    </div>
  );
}

function CvField({ userId, initial }: { userId: string; initial: string | null }) {
  const [name, setName] = useState(initial);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function send(init: RequestInit): Promise<{ name?: string } | null> {
    setBusy(true);
    setError(null);
    try {
      const res = await fetch('/api/v1/me/cv', init);
      const body = (await res.json().catch(() => ({}))) as { name?: string; message_ar?: string };
      if (res.ok) return body;
      setError(body.message_ar ?? (res.status === 413 ? 'الملف أكبر من المسموح (5 ميجابايت). صغّره ثم ارفعه' : `تعذّرت العملية (رمز ${res.status}). حاول مرة أخرى`));
    } catch {
      setError(NO_REPLY);
    } finally {
      setBusy(false);
    }
    return null;
  }

  async function upload(file: File) {
    const problem = cvProblem(file.name, file.size);
    if (problem) return setError(problem);
    const body = new FormData();
    body.set('file', file);
    const ok = await send({ method: 'POST', body });
    if (ok) setName(ok.name ?? file.name);
  }

  return (
    <div className="rounded-xl border border-line bg-paper p-4 sm:col-span-2">
      <label htmlFor="tp-cv" className="block text-sm font-bold text-navy">السيرة الذاتية CV (اختياري)</label>
      <p className="mt-1 text-xs text-ink-muted">PDF أو Word أو صورة، حتى 5 ميجابايت. تُرفع فور اختيارها، وتراها أنت وإدارة مركزك والأكاديمية.</p>
      {name ? (
        <p className="mt-3 flex flex-wrap items-center gap-x-4 gap-y-2 text-sm">
          <a href={`/api/v1/people/${userId}/cv`} target="_blank" rel="noreferrer" className="break-all font-bold text-navy underline">{name}</a>
          <button type="button" disabled={busy} className="font-bold text-bad-fg underline" onClick={async () => { if (await send({ method: 'DELETE' })) setName(null); }}>حذف</button>
        </p>
      ) : null}
      <input
        id="tp-cv"
        type="file"
        accept={CV_ACCEPT}
        disabled={busy}
        className="mt-3 block w-full text-sm text-ink file:me-3 file:rounded-lg file:border-0 file:bg-navy-50 file:px-4 file:py-2 file:font-bold file:text-navy"
        onChange={(e) => {
          const f = e.target.files?.[0];
          e.target.value = '';
          if (f) void upload(f);
        }}
      />
      <div aria-live="polite">
        {busy ? <p className="mt-2 text-sm text-ink-muted">جارٍ التنفيذ…</p> : null}
        {error ? <p className="mt-2 text-sm font-bold text-bad-fg">{error}</p> : null}
      </div>
    </div>
  );
}

export function TeacherProfileForm({ userId, values, gate = false }: { userId: string; values: TeacherProfileValues; gate?: boolean }) {
  const router = useRouter();
  const ready = useHydrated();
  const formRef = useRef<HTMLFormElement>(null);
  const [busy, setBusy] = useState(false);
  const [errors, setErrors] = useState<ProfileErrors>({});
  const [failure, setFailure] = useState<string | null>(null);
  const [saved, setSaved] = useState(false);
  const [phone, setPhone] = useState(display(values.phone));
  const [whatsapp, setWhatsapp] = useState(display(values.whatsapp));

  async function submit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const f = new FormData(e.currentTarget);
    setSaved(false);
    setFailure(null);
    const badDate = formRef.current?.querySelector<HTMLInputElement>('#tp-birth_date')?.validity.badInput;
    const { errors: found, args } = checkTeacherProfile((k) => String(f.get(k) ?? ''), today());
    if (badDate) found.birth_date = 'تاريخ الميلاد غير مكتمل. اختر اليوم والشهر والسنة، أو امسحه';
    setErrors(found);
    const first = (Object.keys(FIELD_TITLE) as ProfileField[]).find((k) => found[k]);
    if (first) {
      document.getElementById(`tp-${first}`)?.focus();
      return;
    }
    setBusy(true);
    try {
      const res = await rpc('save_my_staff_details', args);
      if (!res.ok) {
        setFailure(res.code === 'internal' ? 'انقطع الاتصال أو حدث عطل في الخادم، وليس الخطأ في بياناتك. ما كتبته باقٍ في الصفحة: أعد المحاولة بعد قليل، وإن تكرر ذلك فأرسل صورة هذه الصفحة إلى إدارة مركزك' : res.message);
        return;
      }
      setSaved(true);
      if (gate) router.replace('/');
      router.refresh();
    } catch {
      setFailure(NO_REPLY);
    } finally {
      setBusy(false);
    }
  }

  const props = (name: ProfileField) => ({
    id: `tp-${name}`,
    name,
    'aria-invalid': errors[name] ? true : undefined,
    'aria-describedby': errors[name] ? `tp-${name}-error` : undefined,
    className: `${inputClass} ${errors[name] ? '!border-bad-fg' : ''}`,
  });
  const preview = (raw: string) => {
    const p = savedPhonePreview(raw);
    return p ? `سيُحفظ هكذا: ${p}` : 'اكتبه مثل 0599123456 أو 00970599123456';
  };
  const wrong = (Object.keys(FIELD_TITLE) as ProfileField[]).filter((k) => errors[k]);

  return (
    <form ref={formRef} noValidate onSubmit={submit} className="space-y-5">
      <div className="grid gap-5 sm:grid-cols-2">
        <Field name="full_name" required error={errors.full_name} wide>
          <input {...props('full_name')} defaultValue={values.full_name} autoComplete="name" />
        </Field>
        <Field name="phone" required error={errors.phone} hint={preview(phone)}>
          <input {...props('phone')} value={phone} onChange={(e) => setPhone(e.target.value)} type="tel" dir="ltr" autoComplete="tel" />
        </Field>
        <Field name="whatsapp" required error={errors.whatsapp} hint={preview(whatsapp)}>
          <input {...props('whatsapp')} value={whatsapp} onChange={(e) => setWhatsapp(e.target.value)} type="tel" dir="ltr" />
          <button type="button" className="mt-1.5 text-sm font-bold text-gold-700 underline" onClick={() => setWhatsapp(phone)}>هو رقم الجوال نفسه</button>
        </Field>
        {values.national_id ? (
          <p className="rounded-xl bg-navy-50 px-4 py-3 text-sm text-ink sm:col-span-2">
            <b className="text-gold-700">رقم الهوية :</b> <b dir="ltr" className="text-navy">{values.national_id}</b>
            <span className="mt-0.5 block text-xs text-ink-muted">إن كان فيه خطأ فاطلب تصحيحه من إدارة مركزك.</span>
          </p>
        ) : null}
        <Field name="birth_date" error={errors.birth_date}>
          <input {...props('birth_date')} type="date" defaultValue={values.birth_date ?? ''} />
        </Field>
        <div>
          <label htmlFor="tp-marital" className="mb-1.5 block text-sm font-bold text-navy">الحالة الاجتماعية</label>
          <select id="tp-marital" name="marital_status" defaultValue={values.marital_status ?? ''} className={inputClass}>
            <option value="">غير محددة</option>
            <option value="single">أعزب / عزباء</option>
            <option value="married">متزوج / متزوجة</option>
            <option value="other">أخرى</option>
            {values.marital_status && !['single', 'married', 'other'].includes(values.marital_status) ? <option value={values.marital_status}>{values.marital_status}</option> : null}
          </select>
        </div>
        <Field name="residence" error={errors.residence}>
          <input {...props('residence')} defaultValue={values.residence ?? ''} />
        </Field>
        <Field name="qualification" error={errors.qualification}>
          <input {...props('qualification')} defaultValue={values.qualification ?? ''} />
        </Field>
        <Field name="specialization" error={errors.specialization} wide>
          <input {...props('specialization')} defaultValue={values.specialization ?? ''} />
        </Field>
        <Field name="quran_memorized_parts" error={errors.quran_memorized_parts}>
          <input {...props('quran_memorized_parts')} inputMode="numeric" defaultValue={values.quran_memorized_parts ?? ''} />
        </Field>
        <Field name="quran_mastered_parts" error={errors.quran_mastered_parts}>
          <input {...props('quran_mastered_parts')} inputMode="numeric" defaultValue={values.quran_mastered_parts ?? ''} />
        </Field>
        <label className="flex items-center gap-2 text-sm font-bold text-navy sm:col-span-2">
          <input type="checkbox" name="full_quran_mastered" defaultChecked={values.full_quran_mastered} className="h-5 w-5 accent-navy" />
          مثبت للقرآن كاملاً
        </label>
        <Field name="tajweed_courses" error={errors.tajweed_courses} hint="سطر لكل دورة: الدورة | الجهة" wide>
          <textarea {...props('tajweed_courses')} rows={3} defaultValue={lines(values.tajweed_courses.map((c) => [c.courseName, c.issuer]))} />
        </Field>
        <Field name="quran_ijazat" error={errors.quran_ijazat} hint="سطر لكل إجازة: الإجازة | السند" wide>
          <textarea {...props('quran_ijazat')} rows={3} defaultValue={lines(values.quran_ijazat.map((c) => [c.title, c.sanad]))} />
        </Field>
        <CvField userId={userId} initial={values.cv_name} />
      </div>
      <div aria-live="assertive">
        {wrong.length ? (
          <div className="rounded-xl border border-bad-bd bg-bad-bg p-4 text-sm text-bad-fg">
            <p className="font-bold">لم تُحفظ البيانات. صحّح ما يلي ثم اضغط حفظ:</p>
            <ul className="mt-2 list-inside list-disc space-y-1">{wrong.map((k) => <li key={k}>{errors[k]}</li>)}</ul>
          </div>
        ) : failure ? (
          <div className="rounded-xl border border-bad-bd bg-bad-bg p-4 text-sm text-bad-fg"><p className="font-bold">لم تُحفظ البيانات.</p><p className="mt-1">{failure}</p></div>
        ) : saved ? (
          <p className="rounded-xl border border-ok-bd bg-ok-bg p-4 text-sm font-bold text-ok-fg">حُفظت بياناتك.</p>
        ) : null}
      </div>
      <button type="submit" disabled={busy || !ready} className={buttonClass}>{busy ? 'جارٍ الحفظ…' : gate ? 'حفظ والدخول إلى الموقع' : 'حفظ بياناتي'}</button>
    </form>
  );
}
