'use client';

// spec/125: نموذج طلب الدورة (جديد، أو معاد للتعديل).
import { useRouter } from 'next/navigation';
import { useState, type FormEvent } from 'react';
import { btnPrimary, Card, Field, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { courseRequestArgs, type CourseRequest, type CourseRequestCenter, type CourseRequestInput } from '@/lib/course-request';
import { DELIVERY_MODE, WEEKDAYS_ORDERED } from '@/lib/labels';
import { useAction } from '@/lib/use-action';

const chip =
  'inline-flex cursor-pointer items-center gap-1.5 rounded-lg border border-line bg-white px-3 py-1.5 text-sm has-[:checked]:border-navy has-[:checked]:bg-navy has-[:checked]:text-white';

export function CourseRequestForm({ centers, current, initialCenter }: { centers: CourseRequestCenter[]; current?: CourseRequest; initialCenter?: string }) {
  const router = useRouter();
  const { busy, error, ready, run } = useAction();
  const [opId] = useState(() => crypto.randomUUID());
  const [missing, setMissing] = useState<string[]>([]);
  const [f, setF] = useState<CourseRequestInput>({
    center: current?.center_id ?? initialCenter ?? (centers.length === 1 ? centers[0]!.id : ''),
    program: current?.program_id ?? '',
    name: current?.name ?? '',
    students: current ? String(current.expected_students) : '',
    start_date: current?.start_date ?? '',
    end_date: current?.end_date ?? '',
    weekdays: current?.weekdays ?? [],
    start_time: current?.start_time.slice(0, 5) ?? '',
    end_time: current?.end_time.slice(0, 5) ?? '',
    gender: current?.gender ?? 'mixed',
    delivery_mode: current?.delivery_mode ?? 'in_person',
    location: current?.location ?? '',
    meeting_link: current?.meeting_link ?? '',
  });
  const set = <K extends keyof CourseRequestInput>(k: K, v: CourseRequestInput[K]) => setF((s) => ({ ...s, [k]: v }));
  const programs = centers.find((c) => c.id === f.center)?.programs ?? [];

  function pickProgram(id: string) {
    const g = programs.find((p) => p.id === id);
    // خصائص البرنامج تُقترح، وتبقى قابلة للتعديل
    setF((s) => ({
      ...s,
      program: id,
      name: s.name.trim() ? s.name : (g?.name ?? ''),
      gender: g?.gender ?? s.gender,
      students: s.students || (g?.capacity ? String(g.capacity) : ''),
      delivery_mode: g?.delivery_mode ?? s.delivery_mode,
    }));
  }

  async function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const r = courseRequestArgs(f, opId, current?.id);
    if (!r.ok) {
      setMissing(r.fields);
      return;
    }
    setMissing([]);
    await run(() => rpc<{ id: string }>('submit_course_request', r.args), {
      refresh: false,
      onOk: (res) => router.push(`/course-requests/${res.id}`),
    });
  }

  const text = (id: keyof CourseRequestInput & string, label: string, extra: Record<string, unknown> = {}) => (
    <Field label={label} htmlFor={`cr-${id}`}>
      <input id={`cr-${id}`} value={f[id] as string} onChange={(e) => set(id, e.target.value as never)} className={inputCls} {...extra} />
    </Field>
  );

  return (
    <Card title="بيانات الدورة" className="w-full">
      <form method="post" onSubmit={onSubmit} className="grid gap-4 sm:grid-cols-2" noValidate>
        <Field label="المركز" htmlFor="cr-center">
          <select id="cr-center" value={f.center} disabled={!!current || centers.length === 1} onChange={(e) => setF((s) => ({ ...s, center: e.target.value, program: '' }))} className={inputCls}>
            <option value="" disabled>اختر المركز</option>
            {centers.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
          </select>
        </Field>
        <Field label="اسم الدورة" htmlFor="cr-program" hint="برامج الدورات المسموحة لمركزك">
          <select id="cr-program" value={f.program} onChange={(e) => pickProgram(e.target.value)} disabled={!f.center} className={inputCls}>
            <option value="" disabled>اختر الدورة</option>
            {programs.map((p) => <option key={p.id} value={p.id}>{p.name}</option>)}
          </select>
        </Field>
        {text('name', 'اسم الدورة في المركز', { maxLength: 120 })}
        {text('students', 'عدد الطلاب', { type: 'number', min: 1, max: 500 })}
        {text('start_date', 'تاريخ البداية', { type: 'date' })}
        {text('end_date', 'تاريخ النهاية', { type: 'date' })}
        <fieldset className="sm:col-span-2">
          <legend className="mb-2 text-sm font-bold text-gold-700">أيام الدورة</legend>
          <div className="flex flex-wrap gap-2">
            {WEEKDAYS_ORDERED.map(([iso, label]) => (
              <label key={iso} className={chip}>
                <input type="checkbox" className="sr-only" checked={f.weekdays.includes(iso)}
                  onChange={() => set('weekdays', f.weekdays.includes(iso) ? f.weekdays.filter((d) => d !== iso) : [...f.weekdays, iso])} />
                {label}
              </label>
            ))}
          </div>
        </fieldset>
        {text('start_time', 'من الساعة', { type: 'time' })}
        {text('end_time', 'إلى الساعة', { type: 'time' })}
        <Field label="الجنس" htmlFor="cr-gender">
          <select id="cr-gender" value={f.gender} onChange={(e) => set('gender', e.target.value)} className={inputCls}>
            <option value="mixed">مختلطة</option>
            <option value="m">ذكور</option>
            <option value="f">إناث</option>
          </select>
        </Field>
        <Field label="طريقة الانعقاد" htmlFor="cr-dm">
          <select id="cr-dm" value={f.delivery_mode} onChange={(e) => set('delivery_mode', e.target.value)} className={inputCls}>
            {Object.entries(DELIVERY_MODE).map(([k, v]) => <option key={k} value={k}>{v.label}</option>)}
          </select>
        </Field>
        {text('location', 'المكان', { maxLength: 200 })}
        {f.delivery_mode !== 'in_person' ? text('meeting_link', 'رابط اللقاء', { maxLength: 500, dir: 'ltr', placeholder: 'https://' }) : null}
        <div className="flex flex-wrap items-center gap-3 sm:col-span-2">
          <button type="submit" className={btnPrimary} disabled={busy || !ready}>{busy ? 'جارٍ الإرسال…' : 'إرسال للاعتماد'}</button>
          {missing.length ? <Notice kind="error">أكمل أو صحّح: {missing.join('، ')}</Notice> : null}
          {error ? <Notice kind="error">{error}</Notice> : null}
        </div>
      </form>
    </Card>
  );
}
