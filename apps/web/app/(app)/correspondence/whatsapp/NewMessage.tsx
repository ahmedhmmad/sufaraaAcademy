'use client';
// رسالة جديدة بثلاث خطوات من أعلى إلى أسفل: لمن؟ ثم ماذا؟ ثم مراجعة وإرسال. لا تخرج رسالة قبل نافذة المراجعة.
import Link from 'next/link';
import { useRef, useState } from 'react';
import { Badge, Notice, btnGhost, btnGold, inputCls } from '@/components/ui';
import { useHydrated } from '@/components/useHydrated';
import { arabicIncludes } from '@/lib/arabic';
import { describe, rpc } from '@/lib/client-api';
import {
  FIELDS, FIELD_LABEL, MISSED_STATES, agoLabel, autoSelected, messagesCount, missedShown, outcomeText, remindedLabel, templatesFor, textProblem,
  type Audience, type CircleOption, type MissedState, type Preview, type SendOutcome, type StaffOption, type StudentOption, type Unrecorded, type WaTemplate,
} from '@/lib/wa-messages';

const WHO: { key: Audience; title: string; hint: string }[] = [
  { key: 'unrecorded', title: 'من لم يرصد', hint: 'المعلمون الذين تركوا حصصاً بلا تسجيل' },
  { key: 'staff', title: 'العاملون', hint: 'معلمون ومشرفون وإدارة' },
  { key: 'guardians', title: 'أولياء الأمور', hint: 'أهالي طلاب حلقة أو دورة' },
];
const card = 'rounded-2xl border border-line bg-white p-4 shadow-card sm:p-5';
const small = 'inline-flex h-10 items-center rounded-xl border border-line bg-white px-3.5 text-sm font-bold text-navy hover:border-gold disabled:opacity-50';
const select = 'h-11 min-w-36 rounded-xl border-[1.5px] border-line bg-white px-3 text-sm';
const toggled = (set: Set<string>, id: string) => { const n = new Set(set); if (!n.delete(id)) n.add(id); return n; };

function Step({ n, title, children }: { n: number; title: string; children: React.ReactNode }) {
  return (
    <section className={card}>
      <h2 className="mb-4 flex items-center gap-2.5 text-lg font-extrabold text-navy">
        <span className="grid size-8 place-items-center rounded-full bg-navy text-sm text-white" aria-hidden="true">{n}</span>
        {title}
      </h2>
      {children}
    </section>
  );
}

function Pick({ on, onChange, children }: { on: boolean; onChange: () => void; children: React.ReactNode }) {
  return (
    <label className={`flex cursor-pointer items-start gap-3 rounded-xl border-[1.5px] p-3 text-sm transition ${on ? 'border-gold bg-gold-50' : 'border-line bg-white hover:border-gold/50'}`}>
      <input type="checkbox" checked={on} onChange={onChange} className="mt-0.5 size-5 shrink-0 accent-gold" />
      <span className="min-w-0 flex-1">{children}</span>
    </label>
  );
}

export function NewMessage({ templates, initial }: { templates: WaTemplate[]; initial: Unrecorded }) {
  const ready = useHydrated();
  const reminder = templates.find((t) => t.code === 'recording_reminder');
  const [who, setWho] = useState<Audience>('unrecorded');
  const [days, setDays] = useState(7);
  const [missed, setMissed] = useState(initial);
  const [staff, setStaff] = useState<StaffOption[] | null>(null);
  const [circles, setCircles] = useState<CircleOption[] | null>(null);
  const [circleSel, setCircleSel] = useState<Set<string>>(new Set());
  const [students, setStudents] = useState<StudentOption[]>([]);
  const [picked, setPicked] = useState<Record<Audience, Set<string>>>({ unrecorded: autoSelected(initial.teachers), staff: new Set(), guardians: new Set() });
  const [q, setQ] = useState('');
  const [title, setTitle] = useState('');
  const [center, setCenter] = useState('');
  const [state, setState] = useState<MissedState | ''>('');
  const [name, setName] = useState(reminder?.title ?? '');
  const [text, setText] = useState(reminder?.body ?? '');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [preview, setPreview] = useState<Preview | null>(null);
  const [result, setResult] = useState<{ ok: boolean; text: string } | null>(null);
  const area = useRef<HTMLTextAreaElement>(null);
  const dialog = useRef<HTMLDialogElement>(null);
  const op = useRef({ key: '', id: '', unknown: false }); // unknown: خرج الطلب ولم يصل رده، فيبقى معرّفه للمحتوى نفسه
  const [loadingStudents, setLoadingStudents] = useState(false);
  const wanted = useRef(''); // آخر طلب طلاب: الرد المتأخر لا يمحو الأحدث

  const sel = picked[who];
  const usable = templatesFor(templates, who);
  const problem = textProblem(text, who);
  const shownStaff = (staff ?? []).filter((s) => (!title || s.titles.includes(title)) && (!center || s.centers.includes(center)) && arabicIncludes(s.name, q));
  const inCenter = missedShown(missed.teachers, '', center);
  const states = MISSED_STATES.map((s) => ({ ...s, n: inCenter.filter((t) => t.state === s.key).length })).filter((s) => s.n);
  const shownMissed = missedShown(missed.teachers, state, center).filter((t) => arabicIncludes(t.name, q));
  const shownCircles = (circles ?? []).filter((c) => (!center || c.center === center) && arabicIncludes(c.name, q));
  const centers = [...new Set(who === 'staff' ? (staff ?? []).flatMap((s) => s.centers) : who === 'guardians' ? (circles ?? []).map((c) => c.center) : missed.teachers.flatMap((t) => t.centers))].sort((a, b) => a.localeCompare(b, 'ar'));
  const setSel = (next: Set<string>) => setPicked((p) => ({ ...p, [who]: next }));

  async function choose(next: Audience) {
    setWho(next); setQ(''); setTitle(''); setCenter(''); setState(''); setError(null); setResult(null);
    // تحديد جديد مع كل نوع: تحديد قديم لا يظهر على الشاشة قد يرسل لمئات بلا قصد
    wanted.current = ''; setLoadingStudents(false); setCircleSel(new Set()); setStudents([]);
    setPicked({ unrecorded: autoSelected(missed.teachers), staff: new Set(), guardians: new Set() });
    // نص قالب لا يصلح للمستلمين الجدد يُستبدل؛ وما كتبه المستخدم بيده يبقى
    const untouched = templates.some((t) => t.body === text);
    if (untouched || !text.trim()) {
      const t = next === 'unrecorded' ? reminder : undefined;
      setText(t?.body ?? ''); setName(t?.title ?? '');
    }
    if (next === 'staff' && !staff) {
      const r = await rpc<StaffOption[]>('wa_staff_options');
      if (r.ok) setStaff(r.data); else setError(r.message);
    }
    if (next === 'guardians' && !circles) {
      const r = await rpc<CircleOption[]>('wa_circle_options');
      if (r.ok) setCircles(r.data); else setError(r.message);
    }
  }
  // المحدَّد هو المعروض: اختيار حالة أو مركز يحدد أهله وحدهم، فلا يُرسَل لمن لا يظهر
  function show(nextState: MissedState | '', nextCenter: string) {
    const s = missedShown(missed.teachers, nextState, nextCenter).length ? nextState : '';
    setState(s); setCenter(nextCenter); setQ('');
    setPicked((p) => ({ ...p, unrecorded: autoSelected(missed.teachers, s, nextCenter) }));
  }
  async function changeDays(d: number) {
    setDays(d); setBusy(true); setError(null);
    const r = await rpc<Unrecorded>('wa_unrecorded', { p_days: d });
    setBusy(false);
    if (!r.ok) return setError(r.message);
    setMissed(r.data); setState(''); setCenter('');
    setPicked((p) => ({ ...p, unrecorded: autoSelected(r.data.teachers) }));
  }
  async function changeCircles(next: Set<string>) {
    setCircleSel(next); setError(null);
    const key = [...next].sort().join();
    wanted.current = key;
    if (!next.size) { setLoadingStudents(false); setStudents([]); setPicked((p) => ({ ...p, guardians: new Set() })); return; }
    setLoadingStudents(true); // لا مراجعة قبل وصول طلاب الحلقات المعروضة
    const r = await rpc<StudentOption[]>('wa_circle_students', { p_circles: [...next] });
    if (wanted.current !== key) return;
    setLoadingStudents(false);
    if (!r.ok) {
      // لا يُعرف طلاب هذا الاختيار: يُفرَّغ كله بدل أن يبقى طلاب اختيار سابق
      setCircleSel(new Set()); setStudents([]); setPicked((p) => ({ ...p, guardians: new Set() }));
      return setError(r.message);
    }
    // من ألغاه المستخدم يبقى ملغى عند إضافة حلقة أخرى
    const known = new Set(students.map((s) => s.id));
    setPicked((p) => ({ ...p, guardians: new Set(r.data.filter((s) => !known.has(s.id) || p.guardians.has(s.id)).map((s) => s.id)) }));
    setStudents(r.data);
  }
  function applyTemplate(t: WaTemplate) {
    if (text.trim() && !templates.some((x) => x.body === text) && !window.confirm('سيحل نص القالب محل ما كتبته. هل تريد المتابعة؟')) return;
    setText(t.body); setName(t.title);
  }
  function insert(field: string) {
    const el = area.current;
    const at = el?.selectionStart ?? text.length;
    const end = el?.selectionEnd ?? at;
    const token = `{${field}}`;
    setText(text.slice(0, at) + token + text.slice(end));
    requestAnimationFrame(() => { el?.focus(); el?.setSelectionRange(at + token.length, at + token.length); });
  }
  const args = () => ({ users: who === 'guardians' ? [] : [...sel], students: who === 'guardians' ? [...sel] : [] });

  async function review() {
    setError(null); setResult(null);
    if (!sel.size) return setError('اختر المستلمين أولاً');
    if (problem) { area.current?.focus(); return setError(problem); }
    setBusy(true);
    const { users, students: st } = args();
    const r = await rpc<Preview>('wa_preview', { p_audience: who, p_users: users, p_students: st, p_body: text, p_days: days });
    setBusy(false);
    if (!r.ok) return setError(r.message);
    if (!r.data.count && !r.data.no_phone.length) return setError(who === 'unrecorded' ? 'رصد هؤلاء المعلمون حصصهم للتو، فلا حاجة لتذكيرهم' : 'لا أحد ممن اخترتهم يمكن مراسلته');
    // معرّف واحد للمحتوى نفسه: ضغطتان، أو إعادة بعد انقطاع الرد، لا ترسلان مرتين
    const key = JSON.stringify([who, text, days, name, [...sel].sort()]);
    if (!op.current.unknown || op.current.key !== key) op.current = { key, id: crypto.randomUUID(), unknown: false };
    setPreview(r.data);
    dialog.current?.showModal();
  }
  async function send() {
    setBusy(true); setError(null);
    op.current.unknown = true;
    try {
      const res = await fetch('/api/v1/whatsapp/send', {
        method: 'POST', headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ id: op.current.id, title: name.trim() || 'رسالة إدارية', audience: who, body: text, days, ...args() }),
      });
      const json = (await res.json().catch(() => null)) as Record<string, unknown> | null;
      if (!json || (!res.ok && typeof json.code !== 'string')) throw new Error('no answer'); // رد الوكيل لا رد التطبيق
      op.current.unknown = false;
      if (!res.ok) return setError(typeof json.message_ar === 'string' ? json.message_ar : describe(String(json.code ?? 'internal'), json.details as Record<string, unknown> | undefined));
      const out = outcomeText(json as unknown as SendOutcome);
      dialog.current?.close();
      setPreview(null); setResult(out);
      // ما أُرسل لا يبقى محدداً، فلا يُعاد بضغطة
      setSel(new Set());
      window.scrollTo({ top: 0, behavior: 'smooth' });
      if (who === 'unrecorded') {
        // «ذُكِّر اليوم» يظهر فوراً، فلا يُحدَّد من ذُكِّر الآن مرة ثانية
        const at = new Date().toISOString();
        setMissed((m) => ({ ...m, teachers: m.teachers.map((t) => (sel.has(t.user_id) && t.has_phone ? { ...t, reminded_at: at } : t)) }));
        const fresh = await rpc<Unrecorded>('wa_unrecorded', { p_days: days });
        if (fresh.ok) setMissed(fresh.data);
      }
    } catch {
      setError('انقطع الاتصال. اضغط «إرسال» مرة أخرى: لن تتكرر الرسالة إن كانت قد خرجت.');
    } finally {
      setBusy(false);
    }
  }

  const list = who === 'unrecorded' ? shownMissed.map((t) => t.user_id) : who === 'staff' ? shownStaff.map((s) => s.user_id) : [];
  return (
    <div className="space-y-4 pb-24">
      {result ? (
        <Notice kind={result.ok ? 'success' : 'info'}>
          <span className="font-bold">{result.text}</span>{' '}
          <Link href="/correspondence/whatsapp?tab=archive" className="font-bold underline">تابعها في الأرشيف</Link>
        </Notice>
      ) : null}

      <Step n={1} title="لمن ترسل؟">
        <div className="grid gap-2 sm:grid-cols-3" role="group" aria-label="نوع المستلمين">
          {WHO.map((w) => (
            <button key={w.key} type="button" aria-pressed={who === w.key} disabled={!ready} onClick={() => void choose(w.key)}
              className={`rounded-2xl border-[1.5px] p-3.5 text-start transition ${who === w.key ? 'border-gold bg-gold-soft shadow-sm' : 'border-line bg-white hover:border-gold/50'}`}>
              <span className="block font-extrabold text-navy">{w.title}{w.key === 'unrecorded' && missed.teachers.length ? ` (${missed.teachers.length})` : ''}</span>
              <span className="mt-0.5 block text-xs leading-5 text-ink-muted">{w.hint}</span>
            </button>
          ))}
        </div>

        {who === 'unrecorded' && states.length > 1 ? (
          <div className="mt-4 flex flex-wrap gap-2" role="group" aria-label="حالة المعلم">
            {[{ key: '' as const, title: 'الكل', n: inCenter.length }, ...states].map((s) => (
              <button key={s.key} type="button" aria-pressed={state === s.key} disabled={!ready || busy} onClick={() => show(s.key, center)}
                className={`h-10 rounded-full border px-4 text-sm font-bold text-navy ${state === s.key ? 'border-gold bg-gold-soft' : 'border-line bg-white hover:border-gold'}`}>
                {s.title} ({s.n})
              </button>
            ))}
          </div>
        ) : null}
        <div className="mt-4 flex flex-wrap items-center gap-2">
          {who === 'unrecorded' ? (
            <select aria-label="الفترة" value={days} disabled={busy} onChange={(e) => void changeDays(Number(e.target.value))} className={select}>
              <option value={7}>آخر 7 أيام</option><option value={14}>آخر 14 يوماً</option><option value={30}>آخر 30 يوماً</option>
            </select>
          ) : null}
          {who === 'staff' ? (
            <select aria-label="المسمى الوظيفي" value={title} onChange={(e) => setTitle(e.target.value)} className={select}>
              <option value="">كل المسميات</option>
              {[...new Set((staff ?? []).flatMap((s) => s.titles))].sort((a, b) => a.localeCompare(b, 'ar')).map((t) => <option key={t}>{t}</option>)}
            </select>
          ) : null}
          {centers.length > 1 ? (
            <select aria-label="المركز" value={center} onChange={(e) => (who === 'unrecorded' ? show(state, e.target.value) : setCenter(e.target.value))} className={select}>
              <option value="">كل المراكز</option>
              {centers.map((c) => <option key={c}>{c}</option>)}
            </select>
          ) : null}
          <input type="search" value={q} onChange={(e) => setQ(e.target.value)} placeholder={who === 'guardians' ? 'ابحث عن حلقة أو دورة' : 'ابحث بالاسم'} aria-label="بحث"
            className="h-11 min-w-40 flex-1 rounded-xl border-[1.5px] border-line bg-white px-3 text-sm" />
          {who !== 'guardians' && list.length ? (
            <>
              <button type="button" className={small} onClick={() => setSel(new Set([...sel, ...list]))}>تحديد الكل</button>
              <button type="button" className={small} disabled={!sel.size} onClick={() => setSel(new Set())}>إلغاء التحديد</button>
            </>
          ) : null}
        </div>

        <div className="mt-3 max-h-[26rem] overflow-y-auto">
          {who === 'unrecorded' ? (
            shownMissed.length ? (
              <div className="space-y-4">
                {MISSED_STATES.map((s) => ({ ...s, teachers: shownMissed.filter((t) => t.state === s.key) })).filter((s) => s.teachers.length).map((s) => (
                  <section key={s.key} aria-label={s.title}>
                    <h3 className="mb-2 text-sm leading-6"><b className="text-navy">{s.title} ({s.teachers.length})</b> <span className="text-ink-muted">{s.hint}</span></h3>
                    <div className="grid gap-2 lg:grid-cols-2">
                      {s.teachers.map((t) => (
                        <Pick key={t.user_id} on={sel.has(t.user_id)} onChange={() => setSel(toggled(sel, t.user_id))}>
                          <span className="flex flex-wrap items-center gap-1.5">
                            <span className="font-bold text-navy">{t.name}</span>
                            {t.reminded_at ? <Badge tone="info">{remindedLabel(t.reminded_at)}</Badge> : null}
                            {t.has_phone ? null : <Badge tone="red">بلا رقم</Badge>}
                          </span>
                          {t.last_seen ? <span className="block text-xs leading-5 text-gold-700">آخر دخول: {agoLabel(t.last_seen)}</span> : null}
                          <span className="mt-1 block whitespace-pre-line leading-6 text-ink-muted">{t.details}</span>
                        </Pick>
                      ))}
                    </div>
                  </section>
                ))}
              </div>
            ) : <p className="py-6 text-center text-sm font-bold text-ok-fg">{missed.teachers.length ? 'لا أحد بهذا البحث.' : 'كل المعلمين رصدوا حصصهم في هذه الفترة.'}</p>
          ) : who === 'staff' ? (
            !staff ? <p className="py-6 text-center text-sm text-ink-muted">جارٍ التحميل…</p> : (
              <div className="grid gap-2 sm:grid-cols-2 xl:grid-cols-3">
                {shownStaff.map((s) => (
                  <Pick key={s.user_id} on={sel.has(s.user_id)} onChange={() => setSel(toggled(sel, s.user_id))}>
                    <span className="flex flex-wrap items-center gap-1.5"><span className="font-bold text-navy">{s.name}</span>{s.has_phone ? null : <Badge tone="red">بلا رقم</Badge>}</span>
                    <span className="block text-xs leading-5 text-ink-muted">{[s.titles.join('، '), s.centers.join('، ')].filter(Boolean).join(' · ')}</span>
                  </Pick>
                ))}
                {shownStaff.length ? null : <p className="col-span-full py-6 text-center text-sm text-ink-muted">لا أحد بهذا البحث.</p>}
              </div>
            )
          ) : !circles ? <p className="py-6 text-center text-sm text-ink-muted">جارٍ التحميل…</p> : (
            <div className="grid gap-2 sm:grid-cols-2 xl:grid-cols-3">
              {shownCircles.map((c) => (
                <Pick key={c.id} on={circleSel.has(c.id)} onChange={() => void changeCircles(toggled(circleSel, c.id))}>
                  <span className="block font-bold text-navy">{c.name}</span>
                  <span className="block text-xs leading-5 text-ink-muted">{c.center} · الطلاب: {c.students}</span>
                </Pick>
              ))}
            </div>
          )}
        </div>
        {who === 'guardians' && students.length ? (
          <details className="mt-3 rounded-xl border border-line p-3">
            <summary className="cursor-pointer text-sm font-bold text-navy">الطلاب المختارون: {sel.size} من {students.length} (اضغط لاستثناء بعضهم)</summary>
            <div className="mt-3 grid max-h-72 gap-2 overflow-y-auto sm:grid-cols-2 xl:grid-cols-3">
              {students.map((s) => <Pick key={s.id} on={sel.has(s.id)} onChange={() => setSel(toggled(sel, s.id))}><span className="font-bold text-navy">{s.name}</span></Pick>)}
            </div>
          </details>
        ) : null}
        {who === 'unrecorded' && missed.no_teacher.length ? (
          <details className="mt-3 text-sm text-ink-muted">
            <summary className="cursor-pointer font-bold text-gold-700">حلقات لم تُرصد ولا معلم رئيسي لها ({missed.no_teacher.length})</summary>
            <p className="mt-2 leading-7">{missed.no_teacher.join('، ')}</p>
          </details>
        ) : null}
      </Step>

      <Step n={2} title="ماذا تكتب؟">
        {usable.length ? (
          <div className="mb-3 flex flex-wrap items-center gap-2">
            <span className="text-sm font-bold text-gold-700">رسالة جاهزة:</span>
            {usable.map((t) => (
              <button key={t.id} type="button" disabled={!ready} aria-pressed={t.body === text} onClick={() => applyTemplate(t)}
                className={`h-10 rounded-full border px-4 text-sm font-bold ${t.body === text ? 'border-gold bg-gold-soft text-navy' : 'border-line bg-white text-navy hover:border-gold'}`}>
                {t.title}
              </button>
            ))}
          </div>
        ) : null}
        <textarea ref={area} value={text} onChange={(e) => setText(e.target.value)} rows={9} maxLength={2000} aria-label="نص الرسالة" placeholder="اكتب الرسالة هنا، أو اختر رسالة جاهزة"
          className="w-full rounded-xl border-[1.5px] border-line bg-white p-3.5 text-base leading-8 text-ink focus:border-gold focus:outline-none focus:ring-[3px] focus:ring-gold/20" />
        {text.trim() && problem ? <p className="mt-1 text-sm font-bold text-warn-fg">{problem}</p> : null}
        <div className="mt-2 flex flex-wrap items-center gap-1.5 text-sm">
          <span className="text-ink-muted">أضف ما يتغير لكل شخص:</span>
          {FIELDS[who].map((f) => <button key={f} type="button" onClick={() => insert(f)} className="h-9 rounded-lg border border-line bg-navy-50 px-3 font-bold text-navy hover:border-gold">{FIELD_LABEL[f]}</button>)}
        </div>
        <label className="mt-4 block text-sm">
          <span className="mb-1 block font-bold text-gold-700">عنوانها في الأرشيف (لا يصل للمستلم)</span>
          <input value={name} onChange={(e) => setName(e.target.value)} maxLength={120} placeholder="مثل: دعوة لاجتماع المعلمين" className={inputCls} />
        </label>
      </Step>

      <div className="sticky bottom-0 z-10 flex flex-wrap items-center gap-3 rounded-2xl border border-line bg-white/95 p-3 shadow-card backdrop-blur">
        <button type="button" className={btnGold} disabled={!ready || busy || loadingStudents} onClick={() => void review()}>{busy && !preview ? 'لحظة…' : 'مراجعة وإرسال'}</button>
        <span className="text-sm text-ink-muted" role="status">{sel.size ? `المختارون: ${sel.size}` : 'لم تختر أحداً بعد'}</span>
        {error && !preview ? <span role="alert" className="text-sm font-bold text-bad-fg">{error}</span> : null}
      </div>

      <dialog ref={dialog} onCancel={(e) => { if (busy) e.preventDefault(); }} onClose={() => { setPreview(null); setError(op.current.unknown && !busy ? 'لم يُعرف هل خرجت الرسالة الأخيرة. راجع الأرشيف قبل أن تغيّرها وترسلها.' : null); }} className="m-auto w-[min(34rem,calc(100vw-1.5rem))] rounded-2xl border border-line bg-white p-0 text-ink shadow-card backdrop:bg-navy-900/60">
        {preview ? (
          <div className="space-y-3 p-5">
            <h3 className="text-lg font-extrabold text-navy">راجع قبل الإرسال</h3>
            <p className="text-sm text-ink-muted">هكذا تصل إلى <b className="text-navy">{preview.sample_name}</b>:</p>
            <div className="max-h-72 overflow-y-auto whitespace-pre-line break-words rounded-xl border border-line bg-paper p-3.5 text-sm leading-7">{preview.sample}</div>
            {preview.names.length > 1 ? (
              <details className="text-sm"><summary className="cursor-pointer font-bold text-navy">المستلمون ({preview.names.length})</summary><p className="mt-1 max-h-40 overflow-y-auto leading-7 text-ink-muted">{preview.names.join('، ')}</p></details>
            ) : null}
            {preview.no_phone.length ? <Notice><b>بلا رقم ولن تصلهم ({preview.no_phone.length}):</b> {preview.no_phone.join('، ')}</Notice> : null}
            {preview.own_phone.length ? <Notice><b>لا رقم لولي أمرهم، فتصل إلى رقم الطالب ({preview.own_phone.length}):</b> {preview.own_phone.join('، ')}</Notice> : null}
            {preview.opted_out ? <Notice>طلبوا عدم المراسلة ولن تصلهم: {preview.opted_out}</Notice> : null}
            {error ? <Notice kind="error">{error}</Notice> : null}
            <div className="flex flex-wrap gap-2 pt-1">
              <button type="button" className={btnGold} disabled={busy || !preview.count} onClick={() => void send()}>{busy ? 'جارٍ الإرسال…' : preview.count ? `إرسال ${messagesCount(preview.count)}` : 'لا رقم للإرسال'}</button>
              <button type="button" className={`${btnGhost} h-11`} disabled={busy} onClick={() => dialog.current?.close()}>رجوع للتعديل</button>
            </div>
          </div>
        ) : null}
      </dialog>
    </div>
  );
}
