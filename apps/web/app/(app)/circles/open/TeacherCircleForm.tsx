'use client';

// D186 (spec/79): المعلم يفتتح حلقة تحفيظ في مركزه بحقولها كاملة كالمشرف (المركز، وبرنامج الكتالوج اختيارياً، والاسم،
// والجنس، والمستوى، والسعة، وبرامج الحلقة، وطريقة الانعقاد، والأيام). يُعيَّن معلمها الرئيسي في القاعدة،
// ثم ينتقل إلى «طلابي» على الحلقة الجديدة لإضافة طلابها.
import { useRouter } from 'next/navigation';
import { useMemo, useState, type FormEvent } from 'react';
import { btnPrimary, Card, Field, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { DELIVERY_MODE, WEEKDAYS_ORDERED } from '@/lib/labels';
import { openCircleArgs, type OpenCircleCenter } from '@/lib/teacher-open-circle';
import { useAction } from '@/lib/use-action';
import { useHifzPrograms } from '@/lib/use-hifz-programs';

const chip =
  'inline-flex cursor-pointer items-center gap-1.5 rounded-lg border border-line bg-white px-3 py-1.5 text-sm has-[:checked]:border-navy has-[:checked]:bg-navy has-[:checked]:text-white';

export function TeacherCircleForm({ centers, initialCenter }: { centers: OpenCircleCenter[]; initialCenter?: string }) {
  const router = useRouter();
  const { busy, error, ready, run } = useAction();
  const { rows: hifzPrograms } = useHifzPrograms();
  const [opId] = useState(() => crypto.randomUUID());
  const [center, setCenter] = useState(initialCenter ?? (centers.length === 1 ? centers[0]!.id : ''));
  const [program, setProgram] = useState('');
  const [name, setName] = useState('');
  const [gender, setGender] = useState('mixed');
  const [level, setLevel] = useState('');
  const [capacity, setCapacity] = useState('');
  const [programs, setPrograms] = useState<string[]>(['hifz']);
  const [weekdays, setWeekdays] = useState<number[]>([]);
  const [delivery, setDelivery] = useState('in_person');
  const [location, setLocation] = useState('');
  const [link, setLink] = useState('');
  const [missing, setMissing] = useState<string[]>([]);

  const catalog = useMemo(() => centers.find((c) => c.id === center)?.programs ?? [], [centers, center]);
  const toggle = <T,>(list: T[], v: T) => (list.includes(v) ? list.filter((x) => x !== v) : [...list, v]);

  function pickProgram(id: string) {
    setProgram(id);
    const g = catalog.find((p) => p.id === id);
    if (!g) return;
    // خصائص البرنامج تُقترح، وتبقى قابلة للتعديل
    if (!name.trim()) setName(g.name);
    if (g.gender) setGender(g.gender);
    if (g.capacity && !capacity) setCapacity(String(g.capacity));
    if (g.delivery_mode) setDelivery(g.delivery_mode);
  }

  async function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const r = openCircleArgs(
      { center, program, name, gender, level, capacity, programs, weekdays, delivery_mode: delivery, location, meeting_link: link },
      opId,
    );
    if (!r.ok) {
      setMissing(r.fields);
      return;
    }
    setMissing([]);
    await run(() => rpc<{ id: string }>('teacher_open_circle', r.args), {
      refresh: false,
      onOk: (c) => router.push(`/students?circle=${c.id}`),
    });
  }

  return (
    <Card title="بيانات الحلقة" className="w-full">
      <form method="post" onSubmit={onSubmit} className="grid gap-4 sm:grid-cols-2" noValidate>
        {centers.length > 1 ? (
          <Field label="المركز" htmlFor="tc-center">
            <select id="tc-center" required value={center} onChange={(e) => { setCenter(e.target.value); setProgram(''); }} className={inputCls}>
              <option value="" disabled>اختر المركز</option>
              {centers.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
            </select>
          </Field>
        ) : (
          <Field label="المركز" htmlFor="tc-center-ro">
            <input id="tc-center-ro" value={centers[0]?.name ?? ''} readOnly className={inputCls} />
          </Field>
        )}
        <Field label="البرنامج (اختياري)" htmlFor="tc-program" hint="برامج التحفيظ التي سمحت الإدارة لمركزك بتنفيذها">
          <select id="tc-program" value={program} onChange={(e) => pickProgram(e.target.value)} className={inputCls} disabled={!center}>
            <option value="">بلا برنامج</option>
            {catalog.map((p) => <option key={p.id} value={p.id}>{p.name}</option>)}
          </select>
        </Field>
        <Field label="اسم الحلقة" htmlFor="tc-name" hint="فريد داخل المركز">
          <input id="tc-name" value={name} onChange={(e) => setName(e.target.value)} required minLength={2} maxLength={120} className={inputCls} />
        </Field>
        <Field label="الجنس" htmlFor="tc-gender">
          <select id="tc-gender" value={gender} onChange={(e) => setGender(e.target.value)} className={inputCls}>
            <option value="mixed">مختلطة</option>
            <option value="m">ذكور</option>
            <option value="f">إناث</option>
          </select>
        </Field>
        <Field label="المستوى" htmlFor="tc-level">
          <input id="tc-level" value={level} onChange={(e) => setLevel(e.target.value)} maxLength={60} className={inputCls} />
        </Field>
        <Field label="السعة القصوى" htmlFor="tc-cap" hint="اتركها فارغة لسعة مفتوحة">
          <input id="tc-cap" type="number" min={1} max={500} value={capacity} onChange={(e) => setCapacity(e.target.value)} className={inputCls} />
        </Field>

        <fieldset className="sm:col-span-2">
          <legend className="mb-2 text-sm font-bold text-gold-700">برامج الحلقة</legend>
          <div className="flex flex-wrap gap-2">
            {hifzPrograms.filter((p) => p.active).map((p) => (
              <label key={p.code} className={chip}>
                <input type="checkbox" className="sr-only" checked={programs.includes(p.code)} onChange={() => setPrograms((s) => toggle(s, p.code))} />
                {p.name}
              </label>
            ))}
          </div>
          <p className="mt-1 text-xs text-ink-muted">لكل طالب برنامج واحد منها يُحدَّد عند تسجيله.</p>
        </fieldset>

        <fieldset className="sm:col-span-2">
          <legend className="mb-2 text-sm font-bold text-gold-700">أيام انعقاد الحلقة ({weekdays.length} {weekdays.length === 1 ? 'يوم' : 'أيام'} في الأسبوع)</legend>
          <div className="flex flex-wrap gap-2">
            {WEEKDAYS_ORDERED.map(([iso, label]) => (
              <label key={iso} className={chip}>
                <input type="checkbox" className="sr-only" checked={weekdays.includes(iso)} onChange={() => setWeekdays((s) => toggle(s, iso))} />
                {label}
              </label>
            ))}
          </div>
        </fieldset>

        <Field label="طريقة الانعقاد" htmlFor="tc-dm">
          <select id="tc-dm" value={delivery} onChange={(e) => setDelivery(e.target.value)} className={inputCls}>
            {Object.entries(DELIVERY_MODE).map(([k, v]) => <option key={k} value={k}>{v.label}</option>)}
          </select>
        </Field>
        <Field label="المكان" htmlFor="tc-loc">
          <input id="tc-loc" value={location} onChange={(e) => setLocation(e.target.value)} maxLength={300} className={inputCls} />
        </Field>
        {delivery !== 'in_person' ? (
          <Field label="رابط اللقاء" htmlFor="tc-link">
            <input id="tc-link" value={link} onChange={(e) => setLink(e.target.value)} maxLength={500} dir="ltr" placeholder="https://" className={inputCls} />
          </Field>
        ) : null}

        <div className="flex flex-wrap items-center gap-3 sm:col-span-2">
          <button type="submit" className={btnPrimary} disabled={busy || !ready}>
            {busy ? 'جارٍ الافتتاح…' : 'افتتاح الحلقة'}
          </button>
          {missing.length ? <Notice kind="error">أكمل أو صحّح: {missing.join('، ')}</Notice> : null}
          {error ? <Notice kind="error">{error}</Notice> : null}
        </div>
      </form>
    </Card>
  );
}
