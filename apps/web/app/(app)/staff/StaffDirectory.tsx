'use client';

// شاشة «المعلمون والطاقم» بتصميم المالك من فيجما (spec/138).
// المقاسات بعرض الحاوية لا الشاشة: الشريط الجانبي يأخذ من العرض.
import Link from 'next/link';
import { useEffect, useRef, useState, type ReactNode } from 'react';
import { KindTag, TeacherKindTags } from '@/components/CircleKind';
import { CredentialsBox } from '@/components/CredentialsBox';
import { Icon } from '@/components/icons';
import { Notice } from '@/components/ui';
import { adminApi } from '@/lib/client-api';
import { academyRoles, filterStaff, initials, matchesNeed, matchesRole, NEEDS, NO_FILTERS, ROLE_TABS, sortStaff, staffHref, studentsOf, studyKinds, type StaffFilters, type StaffRow, type StaffSort } from '@/lib/staff-directory';
import type { CenterRef } from '@/lib/staff-people';
import { KIND_FILTERS } from '@/lib/teaching-kind-filter';
import { useAction } from '@/lib/use-action';
import { AssignToCircle } from '../circles/[id]/Members';

export interface AssignableCircle { id: string; name: string; type: string; center: string; center_id: string }
export interface StaffDirectoryProps {
  rows: StaffRow[];
  centers: CenterRef[];
  titles: Record<string, string>;
  initial: StaffFilters;
  meId: string;
  canReset: boolean;
  /** حلقات المراكز التي يملك المستخدم الإسناد فيها */
  assignable: AssignableCircle[];
  assignCenters: 'all' | string[];
}

type Overlay = { type: 'filters' } | { type: 'profile' | 'assign'; id: string } | { type: 'password'; id: string; back: boolean };
type Popup = { id: string; field: string };

const PATHS = {
  more: 'M12 5v.1m0 6.9v.1m0 6.9v.1',
  copy: 'M8 8h12v12H8zM16 4H4v12',
  key: 'M14 8a4 4 0 1 1 8 0 4 4 0 0 1-8 0Zm1 3-9 9H3v-3l3-3h2v-2l4-4',
  phone: 'M6 3h3l1 5-2 2a13 13 0 0 0 6 6l2-2 5 1v3a2 2 0 0 1-2 2C10 20 4 14 4 5a2 2 0 0 1 2-2Z',
  sort: 'M9 5 6 2 3 5m3-3v15m9 2 3 3 3-3m-3 3V7',
  down: 'm6 9 6 6 6-6',
  left: 'm14 6-6 6 6 6',
} as const;
function Glyph({ name, className = 'h-4 w-4' }: { name: keyof typeof PATHS; className?: string }) {
  return <svg aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={name === 'more' ? 3 : 1.65} strokeLinecap="round" strokeLinejoin="round" className={`shrink-0 ${className}`}><path d={PATHS[name]} /></svg>;
}

const btn = 'inline-flex min-h-11 items-center justify-center gap-1.5 rounded-lg px-3 text-sm font-bold';
const secondary = `${btn} border border-line bg-white text-navy hover:bg-navy-50`;
const goldText = `${btn} text-gold-700 hover:bg-gold-soft`;
const iconBtn = 'inline-grid h-11 w-11 shrink-0 place-items-center rounded-lg text-navy hover:bg-navy-50';
const ROSTER = 'grid grid-cols-[minmax(205px,1.45fr)_minmax(135px,1fr)_minmax(215px,1.5fr)_minmax(82px,.5fr)_minmax(165px,.9fr)_minmax(140px,.8fr)] gap-x-2 px-3 [@container(min-width:1130px)]:gap-x-4 [@container(min-width:1130px)]:px-5';
const ACADEMY = 'grid grid-cols-[minmax(200px,1.8fr)_minmax(150px,1fr)_minmax(160px,1.2fr)_minmax(140px,.7fr)] gap-x-4 px-5';
const MIDDLE = 'grid grid-cols-[minmax(210px,1fr)_minmax(290px,1.45fr)_minmax(180px,.7fr)] gap-x-4 px-4';
const shade = (i: number) => (i % 2 ? 'bg-navy-50/70' : 'bg-white');
const KIND_WORD = { hifz: 'تحفيظ', course: 'دورات' } as const;

function Modal({ title, side = false, locked = false, close, children }: { title: string; side?: boolean; locked?: boolean; close: () => void; children: ReactNode }) {
  const ref = useRef<HTMLDialogElement>(null);
  useEffect(() => {
    const dialog = ref.current;
    const previous = document.activeElement instanceof HTMLElement ? document.activeElement : null;
    const overflow = document.body.style.overflow;
    dialog?.showModal();
    document.body.style.overflow = 'hidden';
    return () => {
      dialog?.close();
      document.body.style.overflow = overflow;
      if (previous?.isConnected) previous.focus({ preventScroll: true });
    };
  }, []);
  const place = side
    ? 'inset-y-0 left-0 right-auto m-0 h-dvh max-h-none w-[420px] max-w-full rounded-s-2xl'
    : 'inset-x-0 bottom-0 top-auto mx-auto mb-0 w-full max-w-full rounded-t-2xl sm:inset-0 sm:m-auto sm:w-[calc(100%-32px)] sm:max-w-md sm:rounded-2xl';
  return (
    <dialog ref={ref} dir="rtl" aria-label={title} onCancel={(e) => { e.preventDefault(); if (!locked) close(); }}
      // Chrome يغلق النافذة عند Esc الثانية ولو مُنع: المقفلة تُفتح من جديد
      onClose={() => { if (ref.current?.open) return; if (locked) ref.current?.showModal(); else close(); }}
      onClick={(e) => { if (e.target === e.currentTarget && !locked) close(); }}
      className={`fixed overflow-y-auto border border-line bg-white p-0 text-ink shadow-lift backdrop:bg-navy-900/40 ${place}`}>
      <div className="min-h-full">
        <div className="sticky top-0 z-10 flex items-center justify-between gap-2 border-b border-line bg-white px-5 py-2">
          <h2 className="text-lg font-extrabold text-navy">{title}</h2>
          {locked ? null : <button type="button" onClick={close} className={iconBtn} aria-label="إغلاق">{Icon.close('h-5 w-5')}</button>}
        </div>
        <div className="p-5">{children}</div>
      </div>
    </dialog>
  );
}

function Avatar({ name, large = false }: { name: string; large?: boolean }) {
  return <span aria-hidden="true" className={`grid shrink-0 place-items-center rounded-full bg-gold-soft font-extrabold text-gold-700 ${large ? 'h-14 w-14 text-xl' : 'h-9 w-9 text-sm'}`}>{initials(name)}</span>;
}

function Account({ active }: { active: boolean }) {
  return (
    <span className={`inline-flex w-fit items-center gap-1 whitespace-nowrap rounded-md px-1.5 py-0.5 text-xs font-bold ${active ? 'bg-ok-bg text-ok-fg' : 'bg-bad-bg text-bad-fg'}`}>
      <span className="h-1.5 w-1.5 rounded-full bg-current" />{active ? 'مفعّل' : 'معطّل'}
    </span>
  );
}

function Students({ r, inline = false }: { r: StaffRow; inline?: boolean }) {
  const kinds = studyKinds(r);
  if (!kinds.length) return <span className="text-ink-muted">—</span>;
  return (
    <div className={inline ? 'flex flex-wrap gap-x-4' : 'grid'}>
      {kinds.map((k) => (
        <span key={k} className="inline-flex items-baseline gap-1 whitespace-nowrap text-sm text-ink-muted">
          <strong className="min-w-4 text-base font-extrabold tabular-nums text-navy">{studentsOf(r, k)}</strong>{KIND_WORD[k]}
        </span>
      ))}
    </div>
  );
}

/** تأكيد ثم إصدار: الكلمة تظهر مرة واحدة، فلا تُغلق النافذة إلا بزرها */
function PasswordDialog({ r, close }: { r: StaffRow; close: () => void }) {
  const reset = useAction();
  const [password, setPassword] = useState<string | null>(null);
  return (
    <Modal title="كلمة مرور جديدة" locked={reset.busy || password !== null} close={close}>
      {password !== null ? <CredentialsBox title={r.name} login={r.login} password={password} onClose={close} /> : (
        <div className="grid gap-4">
          <div className="flex items-start gap-3">
            <span className="grid h-11 w-11 shrink-0 place-items-center rounded-xl bg-gold-soft text-gold-700"><Glyph name="key" className="h-5 w-5" /></span>
            <div>
              <p className="font-extrabold text-navy">إصدار كلمة مرور جديدة لـ {r.name}؟</p>
              <p className="mt-1 text-sm text-ink-muted">تتوقف كلمة المرور الحالية، وتظهر لك الجديدة مرة واحدة لتسلّمها له.</p>
            </div>
          </div>
          {reset.error ? <Notice kind="error">{reset.error}</Notice> : null}
          <div className="flex flex-wrap justify-end gap-2">
            <button type="button" className={secondary} disabled={reset.busy} onClick={close}>إلغاء</button>
            <button type="button" className={`${btn} bg-navy text-white hover:bg-navy-900 disabled:opacity-60`} disabled={reset.busy || !reset.ready}
              onClick={() => reset.run(() => adminApi<{ temporary_password: string }>(`/users/${r.id}/reset-password`, {}), { onOk: (d) => setPassword(d.temporary_password) })}>
              {reset.busy ? 'جارٍ الإصدار…' : 'إصدار كلمة المرور'}
            </button>
          </div>
        </div>
      )}
    </Modal>
  );
}

export function StaffDirectory({ rows: all, centers, titles, initial, meId, canReset, assignable, assignCenters }: StaffDirectoryProps) {
  const [filters, setFilters] = useState(initial);
  const [sort, setSort] = useState<{ key: StaffSort; asc: boolean } | null>(null);
  const [overlay, setOverlay] = useState<Overlay | null>(null);
  const [popup, setPopup] = useState<Popup | null>(null);
  const [notice, setNotice] = useState('');

  // المرشحات في الرابط: الرجوع من ملف الشخص يعيد القائمة كما كانت
  const href = staffHref(filters);
  const lastHref = useRef(href);
  useEffect(() => {
    if (lastHref.current === href) return;
    lastHref.current = href;
    window.history.replaceState(null, '', href);
  }, [href]);
  useEffect(() => {
    if (!notice) return;
    const t = setTimeout(() => setNotice(''), 3000);
    return () => clearTimeout(t);
  }, [notice]);
  useEffect(() => {
    if (!popup) return;
    const onKey = (e: KeyboardEvent) => { if (e.key === 'Escape') setPopup(null); };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [popup]);

  const title = (r: string) => titles[r] ?? r;
  const set = (patch: Partial<StaffFilters>) => { setPopup(null); setFilters((f) => ({ ...f, ...patch })); };
  const clear = () => set(NO_FILTERS);
  const open = (o: Overlay) => { setPopup(null); setOverlay(o); };
  const academy = filters.role === 'academy';
  const matched = filterStaff(all, filters);
  const rows = sort ? sortStaff(matched, sort.key, sort.asc, title) : matched;
  const target = overlay && 'id' in overlay ? all.find((r) => r.id === overlay.id) : undefined;
  const needs = NEEDS.map(([key, label]) => ({ key, label, count: all.filter((r) => matchesNeed(r, key)).length })).filter((n) => n.count || filters.need === n.key);
  const chips = ([
    ['q', filters.q.trim()],
    ['role', filters.role && ROLE_TABS.find(([k]) => k === filters.role)?.[1]],
    ['center', filters.center && (centers.find((c) => c.id === filters.center)?.name ?? 'مركز محدد')],
    ['kind', filters.kind && KIND_FILTERS.find(([k]) => k === filters.kind)?.[1]],
    ['status', filters.status && (filters.status === 'active' ? 'حسابات مفعّلة' : 'حسابات معطّلة')],
    ['need', filters.need && NEEDS.find(([k]) => k === filters.need)?.[1]],
  ] as [keyof StaffFilters, string | undefined][]).filter(([, label]) => label);

  const canAssign = (r: StaffRow) => r.teacherCenters.some((c) => assignCenters === 'all' || assignCenters.includes(c));
  const canPassword = (r: StaffRow) => canReset && !!r.login && r.id !== meId;
  const roleText = (r: StaffRow) => r.roles.map(title).join(' · ') || 'بلا مركز ولا منصب';

  async function copy(value: string) {
    try { await navigator.clipboard.writeText(value); setNotice('تم النسخ'); }
    catch { setNotice('تعذّر النسخ. حدّد النص وانسخه.'); }
  }

  /** زر يفتح قائمة صغيرة فوق الصفوف؛ الضغط خارجها أو Esc يغلقها */
  function pop(r: StaffRow, field: string, label: string, button: ReactNode, content: ReactNode) {
    const on = popup?.id === r.id && popup.field === field;
    return (
      <div className={`relative shrink-0 ${on ? 'z-30' : ''}`} onClick={(e) => e.stopPropagation()}>
        <button type="button" aria-label={label} aria-expanded={on} className={iconBtn} onClick={() => setPopup(on ? null : { id: r.id, field })}>{button}</button>
        {on ? (
          <>
            <button type="button" aria-label="إغلاق القائمة" tabIndex={-1} onClick={() => setPopup(null)} className="fixed inset-0 z-0 cursor-default" />
            <div className="absolute end-0 top-full z-10 grid w-max min-w-44 max-w-[260px] gap-1 rounded-xl border border-line bg-white p-1.5 text-sm shadow-lift">{content}</div>
          </>
        ) : null}
      </div>
    );
  }
  const plus = (n: number) => <bdi dir="ltr" className="rounded-md bg-navy-50 px-1.5 text-sm font-bold leading-6 ring-1 ring-navy-100">+{n}</bdi>;

  const person = (r: StaffRow) => (
    <div className="flex min-h-11 min-w-0 items-center gap-2.5">
      <Avatar name={r.name} />
      <div className="min-w-0 flex-1">
        <button type="button" title={r.name} onClick={(e) => { e.stopPropagation(); open({ type: 'profile', id: r.id }); }} className="block w-full truncate text-start text-base font-extrabold leading-6 text-navy hover:underline">{r.name}</button>
        <div className="flex min-w-0 flex-wrap items-center gap-x-1.5 text-sm leading-5 text-ink-muted">{roleText(r)}{r.active ? null : <Account active={false} />}</div>
      </div>
    </div>
  );
  const centersCell = (r: StaffRow) => (
    <div className="flex min-w-0 items-center text-sm">
      <span className="min-w-0 truncate" title={r.centers[0]?.name}>{r.centers[0]?.name ?? '—'}</span>
      {r.centers.length > 1 ? pop(r, 'centers', `كل مراكز ${r.name}`, plus(r.centers.length - 1), r.centers.map((c) => <Link key={c.id} href={`/centers/${c.id}`} className="rounded-lg px-3 py-2 font-bold text-navy hover:bg-navy-50">{c.name}</Link>)) : null}
    </div>
  );
  const studiesCell = (r: StaffRow, counts = false) => {
    if (r.idle) {
      return (
        <div className="flex flex-wrap items-center gap-x-2 text-sm">
          <span className="text-ink-muted">بلا حلقة</span>
          {canAssign(r) ? <button type="button" onClick={(e) => { e.stopPropagation(); open({ type: 'assign', id: r.id }); }} className="min-h-11 whitespace-nowrap font-bold text-gold-700 underline decoration-gold underline-offset-4">إسناد حلقة</button> : null}
        </div>
      );
    }
    const kinds = studyKinds(r);
    if (!kinds.length) return <span className="text-ink-muted">—</span>;
    const rest = r.studies.length - kinds.length;
    return (
      <div className="flex min-w-0 items-center gap-1 text-sm">
        <ul className="grid min-w-0 flex-1 gap-1">
          {kinds.map((k) => {
            const s = r.studies.find((x) => x.kind === k)!;
            return (
              <li key={k} className={`grid min-w-0 items-center gap-1.5 ${counts ? 'grid-cols-[minmax(0,1fr)_84px_64px]' : 'grid-cols-[minmax(0,1fr)_auto]'}`}>
                <span className="truncate font-bold text-ink" title={s.name}>{s.name}</span>
                <KindTag type={k} short />
                {counts ? <span className="whitespace-nowrap text-ink-muted"><strong className="text-base font-extrabold tabular-nums text-navy">{studentsOf(r, k)}</strong> طالب</span> : null}
              </li>
            );
          })}
        </ul>
        {rest > 0 ? pop(r, 'studies', `كل حلقات ودورات ${r.name}`, plus(rest), r.studies.map((s) => (
          <Link key={s.id} href={`/circles/${s.id}`} className="flex items-center justify-between gap-3 rounded-lg px-3 py-1.5 font-bold text-navy hover:bg-navy-50"><span>{s.name}</span><KindTag type={s.kind} short /></Link>
        ))) : null}
      </div>
    );
  };
  const phoneCell = (r: StaffRow) => (
    <div className="flex min-w-0 items-center">
      <bdi dir="ltr" className="whitespace-nowrap text-sm tabular-nums text-navy">{r.phone || '—'}</bdi>
      {r.phone ? <button type="button" className={iconBtn} title="نسخ رقم الجوال" aria-label={`نسخ رقم جوال ${r.name}`} onClick={(e) => { e.stopPropagation(); void copy(r.phone); }}><Glyph name="copy" /></button> : null}
    </div>
  );
  const actionsCell = (r: StaffRow) => (
    <div className="flex items-center justify-between">
      <Link href={`/staff/${r.id}`} prefetch={false} onClick={(e) => e.stopPropagation()} className={`${btn} whitespace-nowrap !px-2 text-navy hover:bg-navy-50`}>فتح الملف<Glyph name="left" className="h-3.5 w-3.5" /></Link>
      {canAssign(r) || canPassword(r) ? pop(r, 'menu', `إجراءات ${r.name}`, <Glyph name="more" className="h-[18px] w-[18px]" />, <>
        {canAssign(r) ? <button type="button" className={`${btn} !justify-start text-navy hover:bg-navy-50`} onClick={() => open({ type: 'assign', id: r.id })}>{Icon.book('h-4 w-4')}إسناد حلقة</button> : null}
        {canPassword(r) ? <button type="button" className={`${btn} !justify-start text-navy hover:bg-navy-50`} onClick={() => open({ type: 'password', id: r.id, back: false })}><Glyph name="key" />كلمة مرور جديدة</button> : null}
      </>) : null}
    </div>
  );
  const position = (r: StaffRow) => academyRoles(r).map(title).join('، ') || '—';

  const heads: [StaffSort, string][] = academy ? [['name', 'الاسم'], ['position', 'المنصب'], ['login', 'اسم الدخول']] : [['name', 'الاسم'], ['center', 'المركز'], ['studies', 'الحلقات والدورات'], ['students', 'الطلاب'], ['phone', 'التواصل']];
  const grid = academy ? ACADEMY : ROSTER;
  const centerSelect = (
    <label className="flex min-h-11 min-w-0 items-center gap-1.5 rounded-lg border border-line bg-white ps-2.5 text-ink-muted">
      {Icon.pin('h-4 w-4 shrink-0')}<span className="shrink-0 text-sm font-bold text-navy">المركز</span>
      <select aria-label="المركز" value={filters.center} onChange={(e) => set({ center: e.target.value })} className="min-h-10 min-w-0 flex-1 rounded-lg bg-white px-1.5 text-sm text-navy">
        <option value="">كل المراكز</option>
        {centers.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
      </select>
    </label>
  );
  const choices = (legend: string, key: 'kind' | 'status', options: readonly (readonly [string, string])[]) => (
    <fieldset>
      <legend className="mb-2 text-sm font-bold text-gold-700">{legend}</legend>
      <div className="flex flex-wrap gap-2">
        {[['', 'الكل'] as const, ...options].map(([v, label]) => <button key={v} type="button" aria-pressed={filters[key] === v} className={filters[key] === v ? `${btn} bg-navy text-white` : secondary} onClick={() => set({ [key]: v })}>{label}</button>)}
      </div>
    </fieldset>
  );

  return (
    <div className="[container-type:inline-size]">
      {needs.length ? (
        <section aria-label="يحتاج إلى إجراء" className="mb-1 flex flex-wrap items-center gap-x-4 gap-y-0 rounded-xl border-s-2 border-gold bg-gold-soft px-3 py-1">
          <h2 className="flex items-center gap-1.5 text-sm font-extrabold text-gold-700">{Icon.alert('h-4 w-4')}يحتاج إلى إجراء</h2>
          <div className="flex min-w-0 flex-wrap items-center gap-1">
            {needs.map((n) => {
              const on = filters.need === n.key;
              return (
                <button key={n.key} type="button" aria-pressed={on} onClick={() => set({ need: on ? '' : n.key })} className={`inline-flex min-h-11 items-center gap-1.5 rounded-lg px-2 text-sm font-bold ${on ? 'bg-navy text-white' : 'text-navy hover:bg-white/75'}`}>
                  {n.label}<bdi className={`rounded-md px-1.5 text-xs font-extrabold leading-5 ${on ? 'bg-white text-navy' : 'bg-white text-gold-700'}`}>{n.count}</bdi>
                </button>
              );
            })}
          </div>
        </section>
      ) : null}

      <section aria-label="البحث والتصفية" className="sticky top-16 z-20 grid gap-2 bg-paper pb-2 pt-3">
        <div className="flex min-w-0 items-center gap-2">
          <label className="flex min-h-11 min-w-0 flex-1 items-center gap-2 rounded-lg border border-line bg-white px-3 text-ink-muted focus-within:ring-2 focus-within:ring-navy">
            {Icon.search('h-[18px] w-[18px] shrink-0')}
            <input type="search" value={filters.q} onChange={(e) => set({ q: e.target.value })} aria-label="ابحث بالاسم أو اسم الدخول" placeholder="ابحث بالاسم أو اسم الدخول" className="min-h-10 min-w-0 flex-1 bg-transparent text-sm text-ink outline-none placeholder:text-ink-muted focus-visible:outline-none" />
          </label>
          <div className="hidden w-64 [@container(min-width:680px)]:block">{centerSelect}</div>
          <button type="button" className={`${secondary} shrink-0`} onClick={() => open({ type: 'filters' })}>{Icon.filter('h-4 w-4')}تصفية<span className="hidden [@container(min-width:680px)]:inline">إضافية</span></button>
        </div>
        <div className="flex flex-wrap items-center justify-between gap-2">
          <div role="group" aria-label="الدور" className="hidden flex-wrap gap-0.5 rounded-xl border border-line bg-white p-0.5 [@container(min-width:680px)]:flex">
            {ROLE_TABS.map(([k, label]) => {
              const on = filters.role === k;
              return (
                <button key={k} type="button" aria-pressed={on} onClick={() => { set({ role: k }); setSort(null); }} className={`inline-flex min-h-11 items-center gap-1.5 rounded-lg px-2.5 text-sm font-bold ${on ? 'bg-navy text-white' : 'text-navy hover:bg-navy-50'}`}>
                  {label}<bdi className={`rounded-md px-1.5 text-xs font-extrabold leading-5 ${on ? 'bg-white/15' : 'bg-navy-50'}`}>{all.filter((r) => matchesRole(r, k)).length}</bdi>
                </button>
              );
            })}
          </div>
          <p aria-live="polite" className="text-sm font-bold tabular-nums text-ink-muted">عرض {rows.length} من {all.length}</p>
        </div>
        {chips.length ? (
          <div className="flex flex-wrap items-center gap-1.5">
            {chips.map(([k, label]) => <button key={k} type="button" aria-label={`إزالة «${label}»`} onClick={() => set({ [k]: '' })} className="inline-flex min-h-9 max-w-full items-center gap-1.5 rounded-lg border border-navy-100 bg-navy-50 px-2.5 text-sm font-bold text-navy"><span className="truncate">{label}</span>{Icon.close('h-3.5 w-3.5 shrink-0')}</button>)}
            <button type="button" className={`${goldText} !min-h-9`} onClick={clear}>مسح الكل</button>
          </div>
        ) : null}
      </section>

      {!rows.length ? (
        <section className="grid justify-items-center gap-3 rounded-xl border border-line bg-white px-4 py-12 text-center">
          <span className="grid h-12 w-12 place-items-center rounded-xl bg-navy-50 text-navy">{Icon.search('h-6 w-6')}</span>
          <h2 className="text-lg font-extrabold text-navy">{all.length ? 'لا توجد نتائج' : 'لا طاقم ظاهر لك بعد'}</h2>
          {all.length ? <><p className="text-sm text-ink-muted">جرّب اسماً آخر أو امسح التصفية لعرض القائمة.</p><button type="button" className={secondary} onClick={clear}>مسح التصفية</button></> : null}
        </section>
      ) : (
        <>
          {/* العرض الواسع: جدول */}
          <div role="table" aria-label="قائمة الطاقم" className={`hidden rounded-2xl border border-line bg-white ${academy ? '[@container(min-width:800px)]:block' : '[@container(min-width:1010px)]:block'}`}>
            <div role="row" className={`${grid} items-center rounded-t-2xl border-b border-gold/50 bg-gold-soft text-sm font-extrabold text-navy`}>
              {heads.map(([key, label]) => {
                const on = sort?.key === key;
                return (
                  <div key={key} role="columnheader" aria-sort={on ? (sort.asc ? 'ascending' : 'descending') : 'none'}>
                    <button type="button" className="flex min-h-11 items-center gap-1.5 whitespace-nowrap hover:text-gold-700" onClick={() => setSort({ key, asc: on ? !sort.asc : key !== 'students' })}>
                      {label}<Glyph name={on ? 'down' : 'sort'} className={`h-3 w-3 text-gold-700 ${on && sort.asc ? 'rotate-180' : ''}`} />
                    </button>
                  </div>
                );
              })}
              <div role="columnheader" className="ps-2">الإجراءات</div>
            </div>
            {rows.map((r, i) => (
              <div role="row" key={r.id} onClick={() => open({ type: 'profile', id: r.id })} className={`${grid} ${shade(i)} min-h-[60px] cursor-pointer items-center border-b border-line py-1 text-sm last:rounded-b-2xl last:border-0 hover:bg-navy-50`}>
                <div role="cell" className="min-w-0">{person(r)}</div>
                {academy ? <>
                  <div role="cell" className="min-w-0">{position(r)}</div>
                  <div role="cell" className="min-w-0 truncate"><bdi dir="ltr">{r.login || '—'}</bdi></div>
                </> : <>
                  <div role="cell" className="min-w-0">{centersCell(r)}</div>
                  <div role="cell" className="min-w-0">{studiesCell(r)}</div>
                  <div role="cell" className="min-w-0"><Students r={r} /></div>
                  <div role="cell" className="min-w-0">{phoneCell(r)}</div>
                </>}
                <div role="cell">{actionsCell(r)}</div>
              </div>
            ))}
          </div>

          {/* العرض المتوسط: ثلاثة أعمدة. مدى مغلق: Tailwind لا يرتب قواعد الحاوية بالعرض */}
          {academy ? null : (
            <ul aria-label="قائمة الطاقم" className="hidden rounded-2xl border border-line bg-white [@container(min-width:800px)_and_(max-width:1009.98px)]:block">
              {rows.map((r, i) => (
                <li key={r.id} onClick={() => open({ type: 'profile', id: r.id })} className={`${MIDDLE} ${shade(i)} cursor-pointer items-center border-b border-line py-2 text-sm first:rounded-t-2xl last:rounded-b-2xl last:border-0 hover:bg-navy-50`}>
                  <div className="min-w-0">{person(r)}<div className="ms-11 flex min-w-0 items-center gap-1.5 text-ink-muted">{Icon.pin('h-4 w-4 shrink-0')}{centersCell(r)}</div></div>
                  <div className="min-w-0">{studiesCell(r, true)}</div>
                  <div className="min-w-0">{phoneCell(r)}{actionsCell(r)}</div>
                </li>
              ))}
            </ul>
          )}

          {/* الجوال: بطاقات */}
          <div className="grid gap-3 [@container(min-width:640px)]:grid-cols-2 [@container(min-width:800px)]:hidden">
            {rows.map((r) => (
              <article key={r.id} onClick={() => open({ type: 'profile', id: r.id })} className="grid min-w-0 cursor-pointer content-between gap-2.5 rounded-2xl border border-line bg-white p-3.5">
                {person(r)}
                <div className="grid gap-1.5 border-y border-line py-2 text-ink-muted">
                  {academy ? <><p className="text-sm text-ink">{position(r)}</p><bdi dir="ltr" className="w-fit text-sm">{r.login}</bdi></> : <>
                    <div className="flex min-w-0 items-center gap-1.5">{Icon.pin('h-4 w-4 shrink-0')}{centersCell(r)}</div>
                    <div className="flex min-w-0 items-center gap-1.5">{Icon.book('h-4 w-4 shrink-0')}<div className="min-w-0 flex-1">{studiesCell(r)}</div></div>
                    <div className="flex min-w-0 items-center gap-1.5">{Icon.students('h-4 w-4 shrink-0')}<Students r={r} inline /></div>
                  </>}
                </div>
                <div className="grid grid-cols-2 gap-2" onClick={(e) => e.stopPropagation()}>
                  {r.phone ? <a className={secondary} href={`tel:${r.phone.replace(/^00/, '+').replace(/[^\d+]/g, '')}`}><Glyph name="phone" />اتصال</a> : <span className="self-center text-center text-sm text-ink-muted">لا رقم جوال</span>}
                  <Link href={`/staff/${r.id}`} prefetch={false} className={secondary}>فتح الملف</Link>
                </div>
              </article>
            ))}
          </div>
        </>
      )}

      {overlay?.type === 'filters' ? (
        <Modal title="تصفية الطاقم" close={() => setOverlay(null)}>
          <div className="grid gap-5">
            <div className="grid gap-3 sm:hidden">
              {centerSelect}
              <label className="grid gap-1 text-sm font-bold text-gold-700">الدور
                <select value={filters.role} onChange={(e) => { set({ role: e.target.value }); setSort(null); }} className="min-h-11 rounded-lg border border-line bg-white px-3 text-sm text-navy">
                  {ROLE_TABS.map(([k, label]) => <option key={k} value={k}>{label} ({all.filter((r) => matchesRole(r, k)).length})</option>)}
                </select>
              </label>
            </div>
            {choices('صفة المعلم', 'kind', KIND_FILTERS)}
            {choices('حالة الحساب', 'status', [['active', 'مفعّل'], ['inactive', 'معطّل']])}
            <div className="flex justify-between gap-2 border-t border-line pt-3">
              <button type="button" className={goldText} onClick={clear}>مسح الكل</button>
              <button type="button" className={`${btn} bg-navy text-white hover:bg-navy-900`} onClick={() => setOverlay(null)}>عرض النتائج ({rows.length})</button>
            </div>
          </div>
        </Modal>
      ) : null}

      {overlay?.type === 'profile' && target ? (
        <Modal key={`p-${target.id}`} side title="بطاقة الموظف" close={() => setOverlay(null)}>
          <div className="grid gap-5">
            <div className="flex items-center gap-3">
              <Avatar name={target.name} large />
              <div className="min-w-0"><h3 className="text-xl font-extrabold leading-7 text-navy">{target.name}</h3><p className="mb-1 text-sm text-ink-muted">{roleText(target)}</p><Account active={target.active} /></div>
            </div>
            <div className="grid gap-1 rounded-xl border border-line bg-paper p-3">
              {([['الجوال', target.phone], ['اسم الدخول', target.login]] as const).map(([label, value]) => (
                <div key={label} className="flex min-w-0 items-center justify-between gap-2">
                  <div className="min-w-0"><p className="text-sm font-bold text-gold-700">{label}</p><bdi dir="ltr" className="block break-all text-sm font-bold text-navy">{value || '—'}</bdi></div>
                  {value ? <button type="button" className={iconBtn} aria-label={`نسخ ${label}`} onClick={() => void copy(value)}><Glyph name="copy" /></button> : null}
                </div>
              ))}
            </div>
            <div>
              <h4 className="text-sm font-bold text-gold-700">المراكز</h4>
              <p className="mt-1 text-sm">{target.centers.length ? target.centers.map((c, i) => <span key={c.id}>{i ? '، ' : ''}<Link href={`/centers/${c.id}`} className="text-navy hover:underline">{c.name}</Link></span>) : '—'}</p>
            </div>
            {target.kinds.length ? <div><h4 className="mb-1 text-sm font-bold text-gold-700">صفة المعلم</h4><div className="flex gap-1.5"><TeacherKindTags kinds={target.kinds} /></div></div> : null}
            {studyKinds(target).map((k) => (
              <section key={k} className="border-t border-line pt-3">
                <div className="mb-2 flex flex-wrap items-center justify-between gap-2"><h4 className="font-extrabold text-navy">{k === 'hifz' ? 'حلقات التحفيظ' : 'الدورات'}</h4><span className="text-sm font-bold tabular-nums text-navy">الطلاب: {studentsOf(target, k)}</span></div>
                <ul className="grid gap-1">
                  {target.studies.filter((s) => s.kind === k).map((s) => <li key={s.id}><Link href={`/circles/${s.id}`} className="flex justify-between gap-3 rounded-lg bg-navy-50 px-3 py-2 text-sm hover:bg-navy-100"><span>{s.name}</span><strong className="shrink-0 tabular-nums text-navy">{s.students} طالب</strong></Link></li>)}
                </ul>
              </section>
            ))}
            {target.idle ? <p className="border-t border-line pt-3 text-sm font-bold text-gold-700">معلم بلا حلقة</p> : null}
            <div className="grid gap-2 border-t border-line pt-4">
              <Link href={`/staff/${target.id}`} className={`${btn} border border-gold/40 bg-gold-gradient text-navy-900 shadow-sm`}>فتح الملف الكامل<Glyph name="left" /></Link>
              {canAssign(target) ? <button type="button" className={secondary} onClick={() => open({ type: 'assign', id: target.id })}>{Icon.book('h-4 w-4')}إسناد حلقة</button> : null}
              {canPassword(target) ? <button type="button" className={secondary} onClick={() => open({ type: 'password', id: target.id, back: true })}><Glyph name="key" />كلمة مرور جديدة</button> : null}
            </div>
            <p role="status" className="text-sm text-ink-muted">{notice}</p>
          </div>
        </Modal>
      ) : null}

      {overlay?.type === 'password' && target ? <PasswordDialog key={`k-${target.id}`} r={target} close={() => setOverlay(overlay.back ? { type: 'profile', id: target.id } : null)} /> : null}

      {overlay?.type === 'assign' && target ? (
        <Modal key={`a-${target.id}`} title="إسناد حلقة أو دورة" close={() => setOverlay(null)}>
          <p className="mb-3 font-bold text-navy">{target.name}</p>
          <AssignToCircle userId={target.id} circles={assignable.filter((c) => target.teacherCenters.includes(c.center_id) && !target.studies.some((s) => s.id === c.id))} />
        </Modal>
      ) : null}

      {notice && !overlay ? <div role="status" className="fixed bottom-4 end-4 z-50 rounded-xl bg-navy px-4 py-3 text-sm font-bold text-white shadow-lift">{notice}</div> : null}
    </div>
  );
}
