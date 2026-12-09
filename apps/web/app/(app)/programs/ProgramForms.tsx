'use client';

import { KindTag, kindStripe } from '@/components/CircleKind';
import { circleHref } from '@/lib/circle-href';
import Link from 'next/link';
import { useState, type FormEvent } from 'react';
import { CollapsibleList } from '@/components/CollapsibleList';
import { Badge, btnGhost, btnPrimary, Card, Field, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { DELIVERY_MODE } from '@/lib/labels';
import { CircleTypeSwitch } from '../circles/[id]/CircleTypeSwitch';
import { QuickAssign } from '../circles/[id]/Members';
import { useAction } from '@/lib/use-action';

export interface Program {
  id: string;
  name: string;
  type: string;
  description: string | null;
  curriculum: string | null;
  delivery_mode: string;
  age_group: string | null;
  gender: string;
  capacity: number | null;
  active: boolean;
  version: number;
  /** كود الدورة في الكتالوج (D114) */
  code?: string | null;
  /** الاسم المختصر في التقارير (D136) */
  short_name?: string | null;
  /** شروط الدورة (D117): المدة والساعات والمكافأة */
  duration_months?: number | null;
  weekly_hours?: number | null;
  total_hours?: number | null;
  reward_amount?: number | null;
  reward_currency?: string | null;
  reward_installment?: number | null;
  reward_every_months?: number | null;
  reward_max_months?: number | null;
  terms_note?: string | null;
  /** كتاب الدورة المعتمد وعدد صفحاته (D142): يُقاس به تقدم الطالب */
  book_title?: string | null;
  book_pages?: number | null;
}

const GENDER_AR: Record<string, string> = { mixed: 'مختلطة', m: 'ذكور', f: 'إناث' };

function Fields({ p, id }: { p?: Program; id: string }) {
  return (
    <>
      <Field label="اسم البرنامج" htmlFor={`${id}-name`}>
        <input id={`${id}-name`} name="name" required minLength={2} maxLength={120} defaultValue={p?.name ?? ''} className={inputCls} />
      </Field>
      <Field label="الاسم المختصر (للتقارير)" htmlFor={`${id}-short`} hint="مثل «دورة تأهيلية»؛ فارغ = الاسم الكامل">
        <input id={`${id}-short`} name="short_name" minLength={2} maxLength={40} defaultValue={p?.short_name ?? ''} className={inputCls} />
      </Field>
      <Field label="كتاب الدورة المعتمد" htmlFor={`${id}-book`} hint="للدورات: يُسجَّل لكل طالب ما قرأه منه من صفحة إلى صفحة، ويُحسب تقدمه بالصفحات">
        <input id={`${id}-book`} name="book_title" minLength={2} maxLength={100} defaultValue={p?.book_title ?? ''} className={inputCls} placeholder="مثل: القراءة العربية" />
      </Field>
      <Field label="عدد صفحات الكتاب" htmlFor={`${id}-pages`} hint="لا يقل عن أعلى صفحة سُجّلت لطالب">
        <input id={`${id}-pages`} name="book_pages" type="number" min={1} max={2000} defaultValue={p?.book_pages ?? ''} className={inputCls} />
      </Field>
      <Field label="النوع" htmlFor={`${id}-type`}>
        <select id={`${id}-type`} name="type" defaultValue={p?.type ?? 'hifz'} className={inputCls}>
          <option value="hifz">حلقة تحفيظ</option>
          <option value="course">دورة</option>
        </select>
      </Field>
      <Field label="المنهج" htmlFor={`${id}-cur`}>
        <input id={`${id}-cur`} name="curriculum" maxLength={300} defaultValue={p?.curriculum ?? ''} className={inputCls} />
      </Field>
      <Field label="طريقة الانعقاد" htmlFor={`${id}-mode`}>
        <select id={`${id}-mode`} name="delivery_mode" defaultValue={p?.delivery_mode ?? 'in_person'} className={inputCls}>
          <option value="in_person">وجاهي</option>
          <option value="online">أونلاين</option>
          <option value="hybrid">وجاهي وأونلاين</option>
        </select>
      </Field>
      <Field label="الفئة العمرية" htmlFor={`${id}-age`}>
        <input id={`${id}-age`} name="age_group" maxLength={200} defaultValue={p?.age_group ?? ''} className={inputCls} />
      </Field>
      <Field label="الجنس" htmlFor={`${id}-gender`}>
        <select id={`${id}-gender`} name="gender" defaultValue={p?.gender ?? 'mixed'} className={inputCls}>
          <option value="mixed">مختلطة</option>
          <option value="m">ذكور</option>
          <option value="f">إناث</option>
        </select>
      </Field>
      <Field label="السعة الافتراضية" htmlFor={`${id}-cap`} hint="اتركها فارغة لسعة مفتوحة">
        <input id={`${id}-cap`} name="capacity" type="number" min={1} max={500} defaultValue={p?.capacity ?? ''} className={inputCls} />
      </Field>
      <div className="sm:col-span-2">
        <Field label="وصف" htmlFor={`${id}-desc`}>
          <input id={`${id}-desc`} name="description" maxLength={1000} defaultValue={p?.description ?? ''} className={inputCls} />
        </Field>
      </div>
    </>
  );
}

function args(f: FormData, p?: Program) {
  const cap = String(f.get('capacity') ?? '').trim();
  return {
    p_id: p?.id ?? null,
    p_name: String(f.get('name')),
    p_type: String(f.get('type')),
    p_description: String(f.get('description') ?? ''),
    p_curriculum: String(f.get('curriculum') ?? ''),
    p_delivery_mode: String(f.get('delivery_mode')),
    p_age_group: String(f.get('age_group') ?? ''),
    p_gender: String(f.get('gender')),
    p_capacity: cap ? Number(cap) : null,
    p_active: p ? p.active : true,
    p_expected_version: p?.version ?? null,
  };
}

/** يحفظ البرنامج ثم اسمه المختصر (D136) وكتاب الدورة (D142) إن تغيّرا */
async function saveProgram(f: FormData, p?: Program) {
  const r = await rpc<{ id: string }>('upsert_program', args(f, p));
  if (!r.ok) return r;
  const short = String(f.get('short_name') ?? '').trim();
  if (short !== (p?.short_name ?? '')) {
    const s = await rpc('set_program_short_name', { p_id: r.data.id, p_short_name: short });
    if (!s.ok) return s;
  }
  const book = String(f.get('book_title') ?? '').trim();
  const pages = Number(f.get('book_pages')) || null;
  if (String(f.get('type')) === 'course' && (book !== (p?.book_title ?? '') || pages !== (p?.book_pages ?? null))) {
    const b = await rpc('set_course_book', { p_program: r.data.id, p_book_title: book, p_book_pages: book ? pages : null });
    if (!b.ok) return b;
  }
  return r;
}

export function ProgramCreate() {
  const { busy, error, ready, run } = useAction();
  const [open, setOpen] = useState(false);
  if (!open)
    return (
      <button type="button" className={btnPrimary} onClick={() => setOpen(true)}>
        برنامج جديد
      </button>
    );
  return (
    <Card title="برنامج جديد (حلقة تحفيظ أو دورة عامة)" className="w-full">
      <form
        className="grid gap-3 sm:grid-cols-2"
        onSubmit={async (e: FormEvent<HTMLFormElement>) => {
          e.preventDefault();
          const f = new FormData(e.currentTarget);
          await run(() => saveProgram(f), { onOk: () => setOpen(false) });
        }}
      >
        <Fields id="pc" />
        <div className="flex flex-wrap items-center gap-2 sm:col-span-2">
          <button type="submit" className={btnPrimary} disabled={busy || !ready}>
            {busy ? 'جارٍ الإنشاء…' : 'إنشاء البرنامج'}
          </button>
          <button type="button" className={btnGhost} onClick={() => setOpen(false)}>
            إلغاء
          </button>
          {error ? <Notice kind="error">{error}</Notice> : null}
        </div>
      </form>
    </Card>
  );
}

export interface ProgramCircle {
  id: string;
  name: string;
  type: string;
  centerId: string;
  center: string;
  teacher: string | null;
}

export function ProgramCard({ p, centers, allowed, circles, teachersByCenter }: { p: Program; centers: { id: string; name: string }[]; allowed: string[]; circles: ProgramCircle[]; teachersByCenter: Record<string, { id: string; name: string }[]> }) {
  const edit = useAction();
  const toggle = useAction();
  const act = useAction();
  const [editing, setEditing] = useState(false);
  const [open, setOpen] = useState(false);
  const allowedSet = new Set(allowed);
  return (
    <article className={`rounded-2xl border border-line bg-white p-5 shadow-card ui-card ${kindStripe(p.type)}`}>
      <div className="flex flex-wrap items-start justify-between gap-2">
        <div className="min-w-0">
          <h3 className="text-lg font-extrabold text-primary-container">{p.code ? <span className="me-2 rounded-lg bg-gold-soft px-2 py-0.5 text-sm text-gold-700">{p.code}</span> : null}{p.name}{p.short_name ? <span className="ms-2 text-sm font-bold text-ink-muted">({p.short_name})</span> : null}</h3>
          {p.type === 'course' ? (
            <p className="text-sm">
              <span className="font-bold text-gold-700">كتاب الدورة : </span>
              <span className="font-bold text-navy">{p.book_title ? `${p.book_title} (${p.book_pages} صفحة)` : 'لم يُحدَّد بعد'}</span>
            </p>
          ) : null}
          {p.description ? <p className="mt-0.5 text-sm text-ink-muted">{p.description}</p> : null}
        </div>
        <div className="flex flex-wrap items-center gap-1.5">
          <KindTag type={p.type} />
          <Badge tone={DELIVERY_MODE[p.delivery_mode]?.tone ?? 'gray'}>{DELIVERY_MODE[p.delivery_mode]?.label}</Badge>
          {p.active ? null : <Badge>موقوف</Badge>}
        </div>
      </div>
      <div className="mt-3 flex flex-wrap items-center justify-between gap-2 text-xs text-ink-muted">
        <span>
          {p.curriculum ? `${p.curriculum} · ` : ''}
          {allowed.length} مراكز مسموحة · {circles.length} منفَّذة
        </span>
        <button type="button" className="font-bold text-primary-container hover:underline" aria-expanded={open} onClick={() => setOpen((v) => !v)}>
          {open ? 'إخفاء التفاصيل' : 'التفاصيل والإدارة'}
        </button>
      </div>
      {open ? (
      <>
      <dl className="mt-3 grid gap-x-6 gap-y-1 text-sm sm:grid-cols-2">
        <div className="flex justify-between gap-3"><dt className="text-ink-muted">المنهج</dt><dd className="font-bold">{p.curriculum ?? '—'}</dd></div>
        <div className="flex justify-between gap-3"><dt className="text-ink-muted">الفئة العمرية</dt><dd className="font-bold">{p.age_group ?? '—'}</dd></div>
        <div className="flex justify-between gap-3"><dt className="text-ink-muted">الجنس</dt><dd className="font-bold">{GENDER_AR[p.gender]}</dd></div>
        <div className="flex justify-between gap-3"><dt className="text-ink-muted">السعة الافتراضية</dt><dd className="font-bold tabular-nums">{p.capacity ?? 'مفتوحة'}</dd></div>
        <div className="flex justify-between gap-3"><dt className="text-ink-muted">حلقات منفَّذة منه</dt><dd className="font-bold tabular-nums">{circles.length}</dd></div>
      </dl>
      {p.type === 'course' ? <ProgramTerms p={p} /> : null}

      <div className="mt-4 border-t border-line-soft pt-3">
        <div className="mb-2 text-xs font-bold text-ink-muted">المراكز المسموح لها بتنفيذ هذا البرنامج</div>
        <div className="flex flex-wrap gap-2">
          {centers.map((c) => {
            const on = allowedSet.has(c.id);
            return (
              <button
                key={c.id}
                type="button"
                aria-pressed={on}
                disabled={toggle.busy || !toggle.ready}
                onClick={() => toggle.run(() => rpc('set_center_program', { p_center: c.id, p_program: p.id, p_allowed: !on }))}
                className={`rounded-full border px-3 py-1.5 text-xs font-bold transition ${on ? 'border-gold bg-gold-50 text-primary-container' : 'border-line bg-white text-ink-muted hover:bg-navy-50'}`}
              >
                {on ? '✓ ' : ''}
                {c.name}
              </button>
            );
          })}
        </div>
        {toggle.error ? <div className="mt-2"><Notice kind="error">{toggle.error}</Notice></div> : null}
      </div>

      {circles.length ? (
        <div className="mt-4 border-t border-line-soft pt-3">
          <div className="mb-2 text-xs font-bold text-ink-muted">الحلقات المنفَّذة من هذا البرنامج ({circles.length})</div>
          <CollapsibleList
            limit={4}
            noun="حلقة"
            listClass="space-y-2"
            items={circles.map((c) => ({
              key: c.id,
              text: `${c.name} ${c.center} ${c.teacher ?? ''}`,
              node: (
              <li className="rounded-xl border border-line bg-navy-50/40 p-3">
                <div className="flex flex-wrap items-start justify-between gap-2">
                  <div className="min-w-0">
                    <Link prefetch={false} href={circleHref(c)} className="block truncate text-sm font-extrabold text-primary-container hover:underline">
                      {c.name}
                    </Link>
                    <span className="text-xs text-ink-muted">{c.center}</span>
                  </div>
                  <CircleTypeSwitch circleId={c.id} type={c.type} />
                </div>
                <div className="mt-2.5 border-t border-line-soft pt-2.5">
                  <QuickAssign circleId={c.id} currentName={c.teacher} teachers={teachersByCenter[c.centerId] ?? []} />
                </div>
              </li>
              ),
            }))}
          />
        </div>
      ) : null}

      <div className="mt-4 flex flex-wrap items-center gap-2">
        <button type="button" className={btnGhost} onClick={() => setEditing((v) => !v)}>
          {editing ? 'إغلاق التعديل' : 'تعديل'}
        </button>
        <button
          type="button"
          className={btnGhost}
          disabled={act.busy || !act.ready}
          onClick={() => act.run(() => rpc('upsert_program', { ...args(new FormData(), p), p_name: p.name, p_type: p.type, p_delivery_mode: p.delivery_mode, p_gender: p.gender, p_description: p.description ?? '', p_curriculum: p.curriculum ?? '', p_age_group: p.age_group ?? '', p_capacity: p.capacity, p_active: !p.active }))}
        >
          {p.active ? 'إيقاف البرنامج' : 'تفعيل البرنامج'}
        </button>
        {act.error ? <Notice kind="error">{act.error}</Notice> : null}
      </div>
      {editing ? (
        <form
          className="mt-3 grid gap-3 rounded-xl bg-navy-50/50 p-3 sm:grid-cols-2"
          onSubmit={async (e: FormEvent<HTMLFormElement>) => {
            e.preventDefault();
            const f = new FormData(e.currentTarget);
            await edit.run(() => saveProgram(f, p), { onOk: () => setEditing(false) });
          }}
        >
          <Fields p={p} id={`pe-${p.id}`} />
          <div className="flex flex-wrap items-center gap-2 sm:col-span-2">
            <button type="submit" className={btnPrimary} disabled={edit.busy || !edit.ready}>
              {edit.busy ? '…' : 'حفظ'}
            </button>
            <span className="text-xs text-ink-muted">التعديل لا يغيّر الحلقات المنفَّذة سابقاً من البرنامج.</span>
            {edit.error ? <Notice kind="error">{edit.error}</Notice> : null}
          </div>
        </form>
      ) : null}
      </>
      ) : null}
    </article>
  );
}

/** شروط الدورة في الكتالوج (D117): المدة (تُحسب منها النهاية المتوقعة)، والساعات، ومكافأة المعلم لحساب الرواتب */
function ProgramTerms({ p }: { p: Program }) {
  const { busy, error, ready, run } = useAction();
  const [editing, setEditing] = useState(false);
  const money = p.reward_amount != null ? `${Number(p.reward_amount)} ${p.reward_currency ?? 'USD'}` : '—';
  const cur = p.reward_currency ?? 'USD';
  // «دفعات» = مبلغ كل دفعة (بطلب المالك): 100 USD كل 3 أشهر بحد أقصى 6 أشهر
  const schedule = p.reward_every_months
    ? `${p.reward_installment != null ? `${Number(p.reward_installment)} ${cur}` : 'دفعة'} كل ${p.reward_every_months} أشهر${p.reward_max_months ? `، بحد أقصى ${p.reward_max_months} أشهر` : ''}`
    : 'مرة واحدة عند انتهاء الدورة';
  const num = (f: FormData, k: string) => {
    const v = String(f.get(k) ?? '').trim();
    return v === '' ? null : Number(v);
  };
  return (
    <div className="mt-4 rounded-xl border border-gold/30 bg-gold-soft/40 p-3 text-sm">
      <div className="mb-1 flex items-center justify-between">
        <span className="text-xs font-bold text-gold-700">المدة والمكافأة</span>
        <button type="button" className="text-xs font-bold text-primary-container hover:underline" onClick={() => setEditing((v) => !v)}>
          {editing ? 'إغلاق' : 'تعديل'}
        </button>
      </div>
      {!editing ? (
        <dl className="grid gap-x-6 gap-y-1 sm:grid-cols-2">
          <div className="flex justify-between gap-3"><dt className="text-ink-muted">المدة</dt><dd className="font-bold">{p.duration_months ? `${p.duration_months} أشهر` : 'مفتوحة'}</dd></div>
          <div className="flex justify-between gap-3"><dt className="text-ink-muted">الساعات</dt><dd className="font-bold tabular-nums">{p.total_hours ? `${Number(p.total_hours)} ساعة${p.weekly_hours ? ` (${Number(p.weekly_hours)} أسبوعياً)` : ''}` : '—'}</dd></div>
          <div className="flex justify-between gap-3"><dt className="text-ink-muted">مكافأة المعلم (الإجمالي)</dt><dd className="font-bold tabular-nums">{money}</dd></div>
          <div className="flex justify-between gap-3"><dt className="text-ink-muted">الصرف</dt><dd className="font-bold">{p.reward_amount != null ? schedule : '—'}</dd></div>
          {p.terms_note ? <p className="text-xs text-ink-muted sm:col-span-2">{p.terms_note}</p> : null}
        </dl>
      ) : (
        <form
          className="grid gap-3 sm:grid-cols-2"
          onSubmit={async (e: FormEvent<HTMLFormElement>) => {
            e.preventDefault();
            const f = new FormData(e.currentTarget);
            await run(
              () =>
                rpc('set_program_terms', {
                  p_id: p.id,
                  p_duration_months: num(f, 'months'),
                  p_weekly_hours: num(f, 'weekly'),
                  p_total_hours: num(f, 'total'),
                  p_reward_amount: num(f, 'reward'),
                  p_reward_currency: String(f.get('currency') ?? 'USD'),
                  p_reward_installment: num(f, 'installment'),
                  p_reward_every_months: num(f, 'every'),
                  p_reward_max_months: num(f, 'max'),
                  p_terms_note: String(f.get('note') ?? ''),
                }),
              { success: 'حُفظت المدة والمكافأة', onOk: () => setEditing(false) },
            );
          }}
        >
          <Field label="المدة بالأشهر (فارغ = مفتوحة)" htmlFor={`t-m-${p.id}`}><input id={`t-m-${p.id}`} name="months" type="number" min={1} max={60} defaultValue={p.duration_months ?? ''} className={inputCls} /></Field>
          <Field label="الساعات أسبوعياً" htmlFor={`t-w-${p.id}`}><input id={`t-w-${p.id}`} name="weekly" type="number" step="0.5" min={0.5} max={60} defaultValue={p.weekly_hours ?? ''} className={inputCls} /></Field>
          <Field label="مجموع الساعات" htmlFor={`t-t-${p.id}`}><input id={`t-t-${p.id}`} name="total" type="number" step="0.5" min={0.5} max={2000} defaultValue={p.total_hours ?? ''} className={inputCls} /></Field>
          <Field label="مكافأة المعلم (المبلغ الإجمالي)" htmlFor={`t-r-${p.id}`}><input id={`t-r-${p.id}`} name="reward" type="number" step="0.01" min={0} defaultValue={p.reward_amount ?? ''} className={inputCls} /></Field>
          <Field label="العملة" htmlFor={`t-c-${p.id}`}><input id={`t-c-${p.id}`} name="currency" maxLength={3} defaultValue={p.reward_currency ?? 'USD'} className={inputCls} /></Field>
          <Field label="مبلغ الدفعة (للصرف على دفعات)" htmlFor={`t-i-${p.id}`}><input id={`t-i-${p.id}`} name="installment" type="number" step="0.01" min={0} defaultValue={p.reward_installment ?? ''} className={inputCls} /></Field>
          <Field label="تُصرف كل (أشهر) — فارغ = مرة واحدة عند الانتهاء" htmlFor={`t-e-${p.id}`}><input id={`t-e-${p.id}`} name="every" type="number" min={1} max={24} defaultValue={p.reward_every_months ?? ''} className={inputCls} /></Field>
          <Field label="بحد أقصى (أشهر)" htmlFor={`t-x-${p.id}`}><input id={`t-x-${p.id}`} name="max" type="number" min={1} max={60} defaultValue={p.reward_max_months ?? ''} className={inputCls} /></Field>
          <Field label="ملاحظات" htmlFor={`t-n-${p.id}`}><input id={`t-n-${p.id}`} name="note" maxLength={500} defaultValue={p.terms_note ?? ''} className={inputCls} /></Field>
          <div className="flex items-center gap-2 sm:col-span-2">
            <button type="submit" className={btnPrimary} disabled={busy || !ready}>{busy ? '…' : 'حفظ'}</button>
            <span className="text-xs text-ink-muted">تغيير المدة لا يمسّ تواريخ انتهاء محددة سابقاً.</span>
          </div>
          {error ? <div className="sm:col-span-2"><Notice kind="error">{error}</Notice></div> : null}
        </form>
      )}
    </div>
  );
}
