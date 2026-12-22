'use client';

import type { FormEvent } from 'react';
import { btnPrimary, Field, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

function Status({ error, done }: { error: string | null; done: string | null }) {
  return (
    <>
      {error ? <Notice kind="error">{error}</Notice> : null}
      {done ? <Notice kind="success">{done}</Notice> : null}
    </>
  );
}

export interface CircleRow {
  id: string;
  name: string;
  type: 'hifz' | 'course';
  gender: string;
  level: string | null;
  capacity: number | null;
  active: boolean;
  version: number;
}

export function CircleEditForm({ circle }: { circle: CircleRow }) {
  const { busy, error, done, ready, run } = useAction();
  async function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const f = new FormData(e.currentTarget);
    const capacity = String(f.get('capacity') ?? '').trim();
    await run(
      () =>
        rpc('upsert_circle', {
          p_id: circle.id,
          p_name: String(f.get('name')),
          p_gender: String(f.get('gender')),
          p_level: String(f.get('level') ?? ''),
          p_capacity: capacity ? Number(capacity) : null,
          p_active: f.get('active') === 'on',
          p_expected_version: circle.version,
        }),
      { success: 'حُفظت التعديلات' },
    );
  }
  return (
    <form method="post" onSubmit={onSubmit} className="grid gap-3 sm:grid-cols-2" noValidate>
      <Field label="الاسم" htmlFor="ce-name">
        <input id="ce-name" name="name" defaultValue={circle.name} required className={inputCls} />
      </Field>
      <Field label="الجنس" htmlFor="ce-gender">
        <select id="ce-gender" name="gender" defaultValue={circle.gender} className={inputCls}>
          <option value="mixed">مختلطة</option>
          <option value="m">ذكور</option>
          <option value="f">إناث</option>
        </select>
      </Field>
      <Field label="المستوى" htmlFor="ce-level">
        <input id="ce-level" name="level" defaultValue={circle.level ?? ''} className={inputCls} />
      </Field>
      <Field label="السعة القصوى" htmlFor="ce-cap">
        <input id="ce-cap" name="capacity" type="number" min={1} max={500} defaultValue={circle.capacity ?? ''} className={inputCls} />
      </Field>
      <label className="flex items-center gap-2 text-sm">
        <input type="checkbox" name="active" defaultChecked={circle.active} /> الحلقة نشطة
      </label>
      <div className="flex flex-wrap items-center gap-2 sm:col-span-2">
        <button type="submit" className={btnPrimary} disabled={busy || !ready}>
          {busy ? 'جارٍ الحفظ…' : 'حفظ'}
        </button>
        <Status error={error} done={done} />
      </div>
    </form>
  );
}

export function AssignTeacherForm({ circleId, teachers }: { circleId: string; teachers: { user_id: string; name: string }[] }) {
  const { busy, error, ready, run } = useAction();
  async function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const f = new FormData(e.currentTarget);
    await run(() => rpc('assign_circle_teacher', { p_circle: circleId, p_user: String(f.get('user')), p_kind: String(f.get('kind')) }));
  }
  if (!teachers.length) return <p className="text-sm text-ink-muted">لا معلمين متاحين في هذا المركز. أضف معلماً من صفحة المركز أولاً.</p>;
  return (
    <form method="post" onSubmit={onSubmit} className="flex flex-wrap items-end gap-2">
      <Field label="المعلم" htmlFor="at-user">
        <select id="at-user" name="user" required defaultValue="" className={`${inputCls} min-w-44`}>
          <option value="" disabled>
            اختر معلماً
          </option>
          {teachers.map((t) => (
            <option key={t.user_id} value={t.user_id}>
              {t.name}
            </option>
          ))}
        </select>
      </Field>
      <Field label="الصفة" htmlFor="at-kind">
        <select id="at-kind" name="kind" defaultValue="main" className={inputCls}>
          <option value="main">رئيسي (يحل محل الحالي)</option>
          <option value="assistant">مساعد</option>
        </select>
      </Field>
      <button type="submit" className={btnPrimary} disabled={busy || !ready}>
        {busy ? '…' : 'تعيين'}
      </button>
      {error ? <Notice kind="error">{error}</Notice> : null}
    </form>
  );
}

export interface CourseRow {
  title: string;
  subject: string | null;
  start_date: string | null;
  end_date: string | null;
  syllabus: string | null;
  pass_mark: number;
  version: number;
}

export function CourseForm({ circleId, course }: { circleId: string; course: CourseRow | null }) {
  const { busy, error, done, ready, run } = useAction();
  async function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const f = new FormData(e.currentTarget);
    await run(
      () =>
        rpc('upsert_course', {
          p_circle: circleId,
          p_title: String(f.get('title')),
          p_subject: String(f.get('subject') ?? ''),
          p_start_date: String(f.get('start') ?? '') || null,
          p_end_date: String(f.get('end') ?? '') || null,
          p_syllabus: String(f.get('syllabus') ?? '') || null,
          p_pass_mark: Number(f.get('pass') || 60),
          ...(course ? { p_expected_version: course.version } : {}),
        }),
      { success: 'حُفظت الدورة' },
    );
  }
  return (
    <form method="post" onSubmit={onSubmit} className="grid gap-3 sm:grid-cols-2" noValidate>
      <Field label="عنوان الدورة" htmlFor="co-title">
        <input id="co-title" name="title" defaultValue={course?.title ?? ''} required className={inputCls} />
      </Field>
      <Field label="المادة" htmlFor="co-subject">
        <input id="co-subject" name="subject" defaultValue={course?.subject ?? ''} placeholder="تجويد، تفسير، متون…" className={inputCls} />
      </Field>
      <Field label="تاريخ البدء" htmlFor="co-start">
        <input id="co-start" name="start" type="date" defaultValue={course?.start_date ?? ''} className={inputCls} />
      </Field>
      <Field label="تاريخ الانتهاء" htmlFor="co-end">
        <input id="co-end" name="end" type="date" defaultValue={course?.end_date ?? ''} className={inputCls} />
      </Field>
      <Field label="درجة النجاح (من 100)" htmlFor="co-pass">
        <input id="co-pass" name="pass" type="number" min={0} max={100} step="0.5" defaultValue={course?.pass_mark ?? 60} className={inputCls} />
      </Field>
      <div className="sm:col-span-2">
        <Field label="المنهج" htmlFor="co-syllabus">
          <textarea id="co-syllabus" name="syllabus" rows={3} defaultValue={course?.syllabus ?? ''} className={inputCls} />
        </Field>
      </div>
      <div className="flex flex-wrap items-center gap-2 sm:col-span-2">
        <button type="submit" className={btnPrimary} disabled={busy || !ready}>
          {busy ? 'جارٍ الحفظ…' : course ? 'حفظ الدورة' : 'إنشاء الدورة'}
        </button>
        <Status error={error} done={done} />
      </div>
    </form>
  );
}

export function EnrollForm({ circleId, students }: { circleId: string; students: { id: string; name: string }[] }) {
  const { busy, error, ready, run } = useAction();
  async function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const f = new FormData(e.currentTarget);
    await run(() => rpc('enroll_student', { p_student: String(f.get('student')), p_circle: circleId, p_client_op_id: crypto.randomUUID() }));
  }
  if (!students.length) return <p className="text-sm text-ink-muted">لا طلاب متاحون للتسجيل (كل طلاب المركز مسجَّلون هنا، أو لا يوجد طلاب بعد).</p>;
  return (
    <form method="post" onSubmit={onSubmit} className="flex flex-wrap items-end gap-2">
      <Field label="تسجيل طالب" htmlFor="en-student">
        <select id="en-student" name="student" required defaultValue="" className={`${inputCls} min-w-52`}>
          <option value="" disabled>
            اختر طالباً
          </option>
          {students.map((s) => (
            <option key={s.id} value={s.id}>
              {s.name}
            </option>
          ))}
        </select>
      </Field>
      <button type="submit" className={btnPrimary} disabled={busy || !ready}>
        {busy ? '…' : 'تسجيل'}
      </button>
      {error ? <Notice kind="error">{error}</Notice> : null}
    </form>
  );
}

export interface CircleDetails {
  id: string;
  delivery_mode: string;
  meeting_link: string | null;
  location: string | null;
  age_group: string | null;
  curriculum: string | null;
  schedule_note: string | null;
  supervisor_name: string | null;
  start_date: string | null;
  group_link: string | null;
  plan_pages_per_day: number | null;
  plan_juz_target: number | null;
  plan_end_date: string | null;
}

export function CircleDetailsForm({ circle }: { circle: CircleDetails }) {
  const { busy, error, done, ready, run } = useAction();
  async function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const f = new FormData(e.currentTarget);
    const v = (k: string) => String(f.get(k) ?? '');
    await run(
      () =>
        rpc('set_circle_details', {
          p_circle: circle.id,
          p_delivery_mode: v('delivery_mode'),
          p_meeting_link: v('meeting_link'),
          p_location: v('location'),
          p_age_group: v('age_group'),
          p_curriculum: v('curriculum'),
          p_schedule_note: v('schedule_note'),
          p_supervisor_name: v('supervisor_name'),
          p_start_date: v('start_date') || null,
          p_group_link: v('group_link'),
          p_plan_pages_per_day: v('plan_pages_per_day') ? Number(v('plan_pages_per_day')) : null,
          p_plan_juz_target: v('plan_juz_target') ? Number(v('plan_juz_target')) : null,
          p_plan_end_date: v('plan_end_date') || null,
        }),
      { success: 'حُفظت تفاصيل الانعقاد' },
    );
  }
  return (
    <form method="post" onSubmit={onSubmit} className="grid gap-3 sm:grid-cols-2" noValidate>
      <Field label="طريقة الانعقاد" htmlFor="cd-mode">
        <select id="cd-mode" name="delivery_mode" defaultValue={circle.delivery_mode} className={inputCls}>
          <option value="in_person">وجاهي</option>
          <option value="online">أونلاين</option>
          <option value="hybrid">وجاهي وأونلاين</option>
        </select>
      </Field>
      <Field label="رابط اللقاء (للأونلاين)" htmlFor="cd-link">
        <input id="cd-link" name="meeting_link" defaultValue={circle.meeting_link ?? ''} dir="ltr" maxLength={500} className={inputCls} placeholder="https://" />
      </Field>
      <Field label="المكان" htmlFor="cd-loc">
        <input id="cd-loc" name="location" defaultValue={circle.location ?? ''} maxLength={300} className={inputCls} />
      </Field>
      <Field label="الفئة العمرية" htmlFor="cd-age">
        <input id="cd-age" name="age_group" defaultValue={circle.age_group ?? ''} maxLength={200} className={inputCls} />
      </Field>
      <Field label="المنهج" htmlFor="cd-cur">
        <input id="cd-cur" name="curriculum" list="cd-cur-list" defaultValue={circle.curriculum ?? ''} maxLength={300} className={inputCls} />
        <datalist id="cd-cur-list">
          <option value="قراءة عربية" />
          <option value="حفظ" />
          <option value="تثبيت" />
        </datalist>
      </Field>
      <Field label="تاريخ بداية الحلقة" htmlFor="cd-start">
        <input id="cd-start" name="start_date" type="date" defaultValue={circle.start_date ?? ''} className={inputCls} />
      </Field>
      <Field label="رابط جروب الحلقة" htmlFor="cd-group">
        <input id="cd-group" name="group_link" defaultValue={circle.group_link ?? ''} dir="ltr" maxLength={500} className={inputCls} placeholder="https://chat.whatsapp.com/…" />
      </Field>
      <Field label="خطة الحلقة: صفحات يومياً للطالب" htmlFor="cd-ppd" hint="رقم موجب، الكسور مقبولة (مثل 0.5 أو 1)">
        <input id="cd-ppd" name="plan_pages_per_day" type="number" step="0.25" min="0.25" max="100" defaultValue={circle.plan_pages_per_day ?? ''} className={inputCls} />
      </Field>
      <Field label="أو: أجزاء مستهدفة بنهاية الفترة" htmlFor="cd-juz" hint="يُستعمل إن لم تُحدَّد الصفحات اليومية">
        <input id="cd-juz" name="plan_juz_target" type="number" min="1" max="30" defaultValue={circle.plan_juz_target ?? ''} className={inputCls} />
      </Field>
      <Field label="نهاية فترة الخطة" htmlFor="cd-end">
        <input id="cd-end" name="plan_end_date" type="date" defaultValue={circle.plan_end_date ?? ''} className={inputCls} />
      </Field>
      <Field label="المشرف" htmlFor="cd-sup">
        <input id="cd-sup" name="supervisor_name" defaultValue={circle.supervisor_name ?? ''} maxLength={200} className={inputCls} />
      </Field>
      <div className="sm:col-span-2">
        <Field label="موعد الانعقاد (أيام ووقت)" htmlFor="cd-note">
          <input id="cd-note" name="schedule_note" defaultValue={circle.schedule_note ?? ''} maxLength={300} className={inputCls} />
        </Field>
      </div>
      <div className="flex items-center gap-3 sm:col-span-2">
        <button type="submit" className={btnPrimary} disabled={busy || !ready}>
          {busy ? 'جارٍ الحفظ…' : 'حفظ التفاصيل'}
        </button>
        {done ? <span className="text-sm text-ok-fg">{done}</span> : null}
        {error ? <Notice kind="error">{error}</Notice> : null}
      </div>
    </form>
  );
}

/** spec/115: هل للدورة «سورة حالية» في تسجيل الأسبوع. تلقائي = كل الدورات عدا التفسير */
export function CourseSurahSetting({ circleId, value }: { circleId: string; value: boolean | null }) {
  const { busy, error, done, ready, run } = useAction();
  return (
    <div className="max-w-md space-y-2">
      <Field label="سورة الدورة الحالية في تسجيل الأسبوع" htmlFor="co-surah">
        <select
          id="co-surah"
          value={value === null ? '' : String(value)}
          disabled={busy || !ready}
          className={inputCls}
          onChange={(e) => {
            const v = e.target.value;
            void run(() => rpc('set_circle_current_surah', { p_circle: circleId, p_enabled: v === '' ? null : v === 'true' }), { success: 'حُفظ' });
          }}
        >
          <option value="">تلقائي (كل الدورات عدا التفسير)</option>
          <option value="true">يكتبها المعلم</option>
          <option value="false">بلا سورة</option>
        </select>
      </Field>
      <Status error={error} done={done} />
    </div>
  );
}
