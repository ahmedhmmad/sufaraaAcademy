'use client';

// رفع تقرير شهر المعلم كما هو (D225، spec/91 م-1 وم-2): يُقرأ الملف في المتصفح، ويُطابَق بطلاب الحلقة في الشهر (من الخادم:
// برامجهم ورصدهم اليومي الفعلي وصلاحيات الرافع)، ويُعرض ما سيُكتب لكل طالب بحالته. لكل صف: ربط يدوي بطالب الحلقة، واختيار
// البرنامج، والاختيار بين الرصد اليومي والملف لمن له رصد، والتخطي؛ ثم «حفظ» يرسل الصفوف الجاهزة والمؤكَّدة في معاملة واحدة.
// D228: الصف غير المطابَق يُسجَّل طالباً جديداً بضغطة من الرافع (اسم مستخدم مؤقت وحساب موقوف حتى هويته)، قبل الحفظ.
import { useRouter } from 'next/navigation';
import { useEffect, useMemo, useRef, useState } from 'react';
import { Badge, btnGhost, btnPrimary, inputCls } from '@/components/ui';
import { adminApi, rpc } from '@/lib/client-api';
import { sha256Hex } from '@/lib/import/work-xlsx';
import {
  aiCellsOf, applyCellFixes, buildPreview, endSuggestions, formatQuranEnd, interpretRow, matchStudent, parseTeacherSheetFile, toImportRow, unsavedRows,
  type ImportRow, type Measure, type ParsedSheet, type PreviewRow, type ProgramCode,
} from '@/lib/import/teacher-month-sheet';

interface CtxStudent {
  id: string;
  name: string;
  program: string | null;
  direction: string | null;
  memorized_juz: number | null;
  can_edit_progress: boolean;
  has_daily: boolean;
  imported: boolean;
  daily: { new_quarters: number; review_quarters: number; reading_pages: number; tathbeet_quarters: number; attendance: number };
}
interface Ctx {
  report_status: string | null;
  can_change_program: boolean;
  /** شهر التقرير مضى: برنامج الطالب فيه (D237) قد يختلف عن برنامجه اليوم */
  past_month?: boolean;
  /** تسجيل برنامج شهر مضى (فترة من أول الشهر) للإدارة وحدها كما في D237 */
  can_backdate_program?: boolean;
  /** D228: تسجيل طالب غير مسجل من التقرير في هذه الحلقة */
  can_create_student: boolean;
  center_id: string;
  ai_enabled: boolean;
  circle_programs: { code: string; name: string; measure: Measure; book_pages?: number | null }[];
  students: CtxStudent[];
}
/** طالب قائم في مركز الحلقة غير مسجل فيها (D118: لا حساب ثانٍ له)، وحلقته النشطة من النوع نفسه إن وُجدت */
interface CenterStudent {
  id: string;
  name: string;
  other_circle: string | null;
  /** مسجل في هذه الحلقة بتاريخ بعد أول شهر التقرير: يُقدَّم بدء تسجيله */
  later?: boolean;
}
interface Decision {
  /** معرّف الطالب، أو null إن فكّ الرافع الربط المقترح */
  student?: string | null;
  program?: string;
  mode?: 'keep' | 'file_total';
  skip?: boolean;
  /** D228: يُسجَّل طالباً جديداً بهذا الاسم */
  create?: string;
  /** الطالب القائم في المركز يُسجَّل في الحلقة (ويُنقل من حلقته الأخرى من النوع نفسه) */
  existing?: string;
}
/** معرّف الطالب الجديد في المعاينة قبل تسجيله */
const NEW = 'new:';
const NEW_OPTION = '__new';
/** معرّف الطالب القائم في المركز قبل تسجيله في الحلقة */
const EX = 'ex:';
type State = 'ok' | 'warn' | 'error' | 'skip';

const th = 'border border-navy bg-gold px-2 py-1.5 text-center text-xs font-extrabold text-navy';
const td = 'border border-navy px-2 py-1 text-center text-xs text-navy align-top';
const KNOWN: Record<ProgramCode, Measure> = { hifz: 'quran', tajweed_improvement: 'quran', arabic_reading: 'book', tathbeet: 'pages' };
const STATE: Record<State, { tone: 'green' | 'gold' | 'red' | 'gray'; label: string }> = {
  ok: { tone: 'green', label: 'جاهز' },
  warn: { tone: 'gold', label: 'يحتاج تأكيداً' },
  error: { tone: 'red', label: 'لا يُكتب حتى يُحسم' },
  skip: { tone: 'gray', label: 'متخطّى' },
};
const DASH = '—';
const num = (v: number | null) => (v === null ? DASH : v);

function rangeCells(r: PreviewRow): [string, string] {
  if (!r.range) return [DASH, DASH];
  if (r.range.kind === 'pages') return [`صفحة ${r.range.from}`, `صفحة ${r.range.to}`];
  return [formatQuranEnd(r.range.from), formatQuranEnd(r.range.to) + (r.range.descending ? ' ↓' : '')];
}

interface Evaluated {
  r: PreviewRow;
  state: State;
  errors: string[];
  warns: string[];
  student: CtxStudent | null;
  payload: ImportRow | null;
}

function evaluate(rows: PreviewRow[], ctx: Ctx, decisions: Record<number, Decision>, fixes: Record<string, string>, center: CenterStudent[]): Evaluated[] {
  const measureOf = (code: string | null | undefined): Measure | null =>
    code ? ctx.circle_programs.find((p) => p.code === code)?.measure ?? KNOWN[code as ProgramCode] ?? null : null;
  const nameOf = (code: string | null | undefined) => ctx.circle_programs.find((p) => p.code === code)?.name ?? code ?? DASH;
  const out = rows.map((r): Evaluated => {
    const d = decisions[r.row] ?? {};
    const errors: string[] = [];
    const warns: string[] = r.issues.filter((i) => i.level === 'warn' && i.field !== 'student' && i.field !== 'program').map((i) => i.message);
    for (const k of ['from', 'to', 'program'] as const) if (fixes[`${r.row}:${k}`]) warns.push(`قراءة مقترحة آلياً ومقبولة: «${r.cells[k]}»`);
    const sid = d.student !== undefined ? d.student : r.match.kind === 'none' ? null : r.match.student.id;
    let student = sid ? ctx.students.find((s) => s.id === sid) ?? null : null;
    const ex = d.existing ? center.find((x) => x.id === d.existing) ?? null : null;
    if (ex) {
      const prog = d.program ?? r.program ?? (ctx.circle_programs.some((p) => p.code === 'hifz') ? 'hifz' : ctx.circle_programs[0]?.code ?? null);
      student = {
        id: EX + ex.id, name: ex.name, program: prog, direction: null, memorized_juz: null, can_edit_progress: true, has_daily: false, imported: false,
        daily: { new_quarters: 0, review_quarters: 0, reading_pages: 0, tathbeet_quarters: 0, attendance: 0 },
      };
      if (!prog || !ctx.circle_programs.some((p) => p.code === prog)) errors.push('اختر للطالب برنامجاً من برامج الحلقة');
      else if (ex.later) warns.push(`«${ex.name}» مسجل في هذه الحلقة بعد بداية الشهر: يُقدَّم بدء تسجيله إلى أول الشهر`);
      else if (ex.other_circle) warns.push(`«${ex.name}» مسجل في حلقة «${ex.other_circle}»: سيُنقل منها إلى هذه الحلقة من أول الشهر`);
      else warns.push(`«${ex.name}» موجود في المركز: سيُسجَّل حسابه القائم في هذه الحلقة من أول الشهر`);
    } else if (d.create !== undefined) {
      const name = d.create.trim().replace(/\s+/g, ' ');
      const prog = d.program ?? r.program ?? (ctx.circle_programs.some((p) => p.code === 'hifz') ? 'hifz' : ctx.circle_programs[0]?.code ?? null);
      student = {
        id: NEW + r.row, name, program: prog, direction: null, memorized_juz: null, can_edit_progress: true, has_daily: false, imported: false,
        daily: { new_quarters: 0, review_quarters: 0, reading_pages: 0, tathbeet_quarters: 0, attendance: 0 },
      };
      if (!ctx.can_create_student) errors.push('لا تملك تسجيل طلاب جدد من التقرير في هذه الحلقة');
      else if (name.length < 2) errors.push('اكتب اسم الطالب الجديد');
      else if (!prog || !ctx.circle_programs.some((p) => p.code === prog)) errors.push('اختر للطالب الجديد برنامجاً من برامج الحلقة');
      else if (matchStudent(name, ctx.students.map((x) => ({ id: x.id, name: x.name, has_month_records: false }))).kind === 'exact')
        errors.push(`«${name}» مسجل في الحلقة: اختره من القائمة بدل تسجيله ثانية`);
      else warns.push(`سيُسجَّل طالباً جديداً في الحلقة باسم «${name}» واسم مستخدم مؤقت، وحسابه موقوف حتى إدخال رقم هويته («بيانات ناقصة»)`);
    }
    if (d.skip) return { r, state: 'skip', errors, warns, student, payload: null };
    if (!student) errors.push('لم يُربط بطالب في الحلقة: اختر طالباً من القائمة، أو إن لم يكن مسجلاً فأضفه للحلقة ثم أعد رفع الملف، أو تخطَّ الصف');
    else if (!d.student && r.match.kind === 'close') warns.push(`مطابقة تقريبية (${r.match.reason}) بـ«${student.name}»`);

    // البرنامج: اختيار الرافع، وإلا برنامج الملف إن اختلف قياسه عن برنامج التسجيل، وإلا برنامج التسجيل
    let program = d.program ?? null;
    if (!program) {
      if (!r.program && r.program_text) errors.push(`البرنامج «${r.program_text}» غير محدد: اختر برنامجاً واحداً`);
      else if (r.program && student && measureOf(r.program) !== measureOf(student.program)) program = r.program;
      else if (!r.program && student && r.range?.kind === 'pages' && measureOf(student.program) !== 'book') {
        // نطاق صفحات كتاب («القاعدة من ص1 إلى 43») وبرنامجه بالسور: برنامج الكتاب الوحيد في الحلقة، يظهر تغييراً يُراجع
        const books = ctx.circle_programs.filter((p) => p.measure === 'book');
        program = books.length === 1 ? books[0]!.code : student.program;
      } else program = student?.program ?? r.program;
    }
    const change = !!student && !!program && program !== student.program;
    if (change) {
      if (!ctx.circle_programs.some((p) => p.code === program)) errors.push(`برنامج «${nameOf(program)}» غير مسموح في الحلقة`);
      else if (!ctx.can_change_program) errors.push(`البرنامج في النظام «${nameOf(student!.program)}» وفي الملف «${nameOf(program)}»: تغييره يحتاج صلاحية إدارة التسجيل`);
      else if (ctx.past_month && !ctx.can_backdate_program) errors.push(`برنامجه في شهر التقرير «${nameOf(student!.program)}» وفي الملف «${nameOf(program)}»: تعديل برنامج شهر مضى للإدارة وحدها، أو اختر له «${nameOf(student!.program)}»`);
      else if (ctx.past_month) warns.push(`سيُسجَّل برنامجه في شهر التقرير «${nameOf(program)}» بدل «${nameOf(student!.program)}»، ولا يتغير برنامجه في الأشهر التالية`);
      else warns.push(`سيتغير البرنامج من «${nameOf(student!.program)}» إلى «${nameOf(program)}»`);
    }
    let mode: 'file_total' | undefined;
    if (student?.has_daily) {
      if (d.mode === 'keep') return { r, state: 'skip', errors: [], warns: ['أُبقي الرصد اليومي'], student, payload: null };
      if (d.mode === 'file_total') {
        mode = 'file_total';
        warns.push('الملف إجمالي الشهر: يُضاف الفرق عن الرصد اليومي');
      } else errors.push('له رصد يومي في هذا الشهر: اختر «أبقِ الرصد اليومي» أو «الملف إجمالي الشهر»');
    }
    if (student && !student.can_edit_progress && (r.juz !== null || r.plan !== null)) warns.push('لن تُكتب الأجزاء المحفوظة والخطة (تحتاج صلاحية تعديل حفظ الطالب)');
    if (student?.imported) warns.push('رُفع له تقرير هذا الشهر سابقاً: يُستبدل');
    let payload: ImportRow | null = null;
    const measure = measureOf(program);
    if (student && measure && !errors.length) {
      const m = toImportRow(r, { student_id: student.id, measure, program: change ? program! : undefined, mode });
      errors.push(...m.blockers);
      if (m.dropped.length) warns.push(`لا يُكتب لهذا البرنامج: ${m.dropped.join('، ')}`);
      if (m.row?.direction && student.direction && m.row.direction !== student.direction) {
        const dirAr = (x: string) => (x === 'desc' ? 'من الناس' : 'من الفاتحة');
        warns.push(`سيتغير اتجاه الحفظ من «${dirAr(student.direction)}» إلى «${dirAr(m.row.direction)}» (كما في نطاق الملف)`);
      }
      // الكتاب له عدد صفحات (القراءة العربية 42): ما بعده يرفضه الخادم فيفشل الملف كله، فيُحسم هنا في صفه
      const book = ctx.circle_programs.find((p) => p.code === program)?.book_pages ?? null;
      const rd = m.row?.reading;
      if (rd && book && rd.to > book) {
        if (rd.from > book) errors.push(`النطاق من صفحة ${rd.from} بعد آخر الكتاب (${book} صفحة)`);
        else {
          warns.push(`صفحة ${rd.to} بعد آخر الكتاب (${book} صفحة): يُكتب حتى صفحة ${book}`);
          m.row = { ...m.row!, reading: { from: rd.from, to: book } };
        }
      }
      payload = errors.length ? null : m.row;
    } else if (student && !measure && !errors.length) errors.push('برنامج الطالب غير معروف');
    else errors.push(...r.issues.filter((i) => i.level === 'error' && i.field !== 'student' && i.field !== 'program').map((i) => i.message));
    return { r, state: errors.length ? 'error' : warns.length ? 'warn' : 'ok', errors: [...new Set(errors)], warns, student, payload };
  });
  // طالب واحد لأكثر من صف (والطالب الجديد باسمه)
  const by = new Map<string, Evaluated[]>();
  const keyOf = (st: CtxStudent) => (st.id.startsWith(NEW) ? NEW + st.name : st.id);
  for (const e of out) if (e.student && e.state !== 'skip') by.set(keyOf(e.student), [...(by.get(keyOf(e.student)) ?? []), e]);
  for (const list of by.values())
    if (list.length > 1)
      for (const e of list) {
        e.errors.push(`طالب واحد لأكثر من صف (الصفوف ${list.map((x) => x.r.row).join('، ')}): غيّر الربط أو تخطَّ أحدها`);
        e.state = 'error';
        e.payload = null;
      }
  return out;
}

export function TeacherSheetUpload({ circleId, month, teacher, center, initialFile }: { circleId: string; month: string; teacher: string | null; center: string | null; initialFile?: File }) {
  const router = useRouter();
  const [sheet, setSheet] = useState<ParsedSheet | null>(null);
  const [ctx, setCtx] = useState<Ctx | null>(null);
  const [file, setFile] = useState<{ name: string; sha: string } | null>(null);
  const [decisions, setDecisions] = useState<Record<number, Decision>>({});
  const [confirmed, setConfirmed] = useState(false);
  /** قائمة «لن يُحفظوا» التي أُقرّت بنصها: تتغير القائمة فيلزم إقرارها من جديد */
  const [ack, setAck] = useState('');
  const [error, setError] = useState<string | null>(null);
  const [done, setDone] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [filter, setFilter] = useState<'all' | State>('all');
  const [fixes, setFixes] = useState<Record<string, string>>({});
  const [suggest, setSuggest] = useState<{ id: string; value: string; model: string; from: string; why?: string }[] | null>(null);
  const [aiNote, setAiNote] = useState<string | null>(null);
  const [centerStudents, setCenter] = useState<CenterStudent[]>([]);
  const monthNo = Number(month.slice(5, 7));

  const preview = useMemo(() => {
    if (!sheet || !ctx) return null;
    return buildPreview(applyCellFixes(sheet, fixes), {
      roster: ctx.students.map((s) => ({ id: s.id, name: s.name, has_month_records: false })),
      teacher, center, month: monthNo,
    });
  }, [sheet, ctx, teacher, center, monthNo, fixes]);
  const rows = useMemo(() => (preview && ctx ? evaluate(preview.rows, ctx, decisions, fixes, centerStudents) : []), [preview, ctx, decisions, fixes, centerStudents]);
  /** الاسم غير المطابَق في الحلقة يُبحث عنه في المركز: المطابق تماماً يُقترح بدل الإنشاء */
  const centerOf = (name: string) => matchStudent(name, centerStudents.map((x) => ({ id: x.id, name: x.name, has_month_records: false })));
  const byId = (id: string) => centerStudents.find((x) => x.id === id) ?? null;
  /** المطابق تماماً (يُختار آلياً في «سجّلهم طلاباً جدداً») */
  const centerMatch = (name: string) => {
    const m = centerOf(name);
    return m.kind === 'exact' ? byId(m.student.id) : null;
  };
  /** الأقرب للاسم فقط في القائمة (لا كل طلاب المركز): المطابق أو المتقارب أو حتى 3 اقتراحات */
  const centerNear = (name: string) => {
    const m = centerOf(name);
    return (m.kind === 'none' ? m.suggestions : [m.student]).map((x) => byId(x.id)!).filter(Boolean);
  };
  const centerLabel = (x: CenterStudent) => (x.later ? ': مسجل في الحلقة بعد بداية الشهر، قدّم تسجيله' : x.other_circle ? ` في حلقة «${x.other_circle}»: انقله إلى هذه الحلقة` : ': سجّله في الحلقة');
  // spec/135: ما يُحسم من الصف نفسه يقترحه النظام، ولا يُرسل للذكاء الاصطناعي
  const [ownFixes, aiCells] = useMemo(() => {
    const read = sheet ? sheet.rows.map((r) => interpretRow(r, sheet.header.working_days)) : [];
    const own = endSuggestions(read);
    return [own, aiCellsOf(read).filter((c) => !own.some((o) => o.id === c.id))] as const;
  }, [sheet]);
  const counts = { ok: 0, warn: 0, error: 0, skip: 0 } as Record<State, number>;
  for (const e of rows) counts[e.state]++;
  const sendable = rows.filter((e) => e.payload && (e.state === 'ok' || e.state === 'warn'));
  const needsConfirm = sendable.some((e) => e.state === 'warn');
  // D303: لا يسقط صف بصمت؛ القائمة تُقرّ قبل الحفظ وتبقى في التقرير الشهري
  const unsaved = unsavedRows(rows.map((e) => ({
    row: e.r.row, name: e.r.name, student_id: e.student?.id ?? null, state: e.state, kept: e.state === 'skip' && !decisions[e.r.row]?.skip, errors: e.errors,
  })));
  const unsavedKey = JSON.stringify([file?.sha, unsaved]);
  const needsAck = unsaved.length > 0 && ack !== unsavedKey;
  const approved = ctx?.report_status === 'approved';
  const shown = rows.filter((e) => filter === 'all' || e.state === filter);
  const decide = (row: number, d: Partial<Decision>) => {
    setDecisions((x) => ({ ...x, [row]: { ...x[row], ...d } }));
    setConfirmed(false);
  };
  // D229 (طلب المالك): تسجيل كل غير المطابَقين طلاباً جدداً دفعة واحدة. المطابَقون تقريبياً يبقون للمراجعة صفاً صفاً،
  // وكل صف يبقى قابلاً للتعديل أو التراجع من قائمته
  const unmatched = ctx?.can_create_student
    ? rows.filter((e) => e.r.match.kind === 'none' && !decisions[e.r.row]?.skip && !decisions[e.r.row]?.student).map((e) => e.r)
    : [];
  const toCreate = unmatched.filter((r) => decisions[r.row]?.create === undefined && !decisions[r.row]?.existing);
  const creating = unmatched.filter((r) => decisions[r.row]?.create !== undefined || !!decisions[r.row]?.existing);
  const bulkCreate = (on: boolean) => {
    setDecisions((x) => {
      const n = { ...x };
      for (const r of on ? toCreate : creating) {
        const ex = on ? centerMatch(r.name) : null;
        n[r.row] = !on ? { ...n[r.row], create: undefined, existing: undefined } : ex ? { ...n[r.row], student: null, existing: ex.id, create: undefined } : { ...n[r.row], student: null, create: r.name };
      }
      return n;
    });
    setConfirmed(false);
  };

  // الرفع الجماعي (م-4): الملف مختار مسبقاً، فيُقرأ عند الفتح
  const started = useRef(false);
  useEffect(() => {
    if (initialFile && !started.current) {
      started.current = true;
      void onFile(initialFile);
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [initialFile]);

  async function onFile(f: File | undefined) {
    setSheet(null);
    setError(null);
    setDone(null);
    setDecisions({});
    setConfirmed(false);
    setFixes({});
    setSuggest(null);
    setAiNote(null);
    if (!f) return;
    setBusy(true);
    try {
      const [parsed, c, sha] = await Promise.all([
        parseTeacherSheetFile(f),
        rpc<Ctx>('teacher_sheet_context', { p_circle: circleId, p_period: `${month}-01` }),
        f.arrayBuffer().then(sha256Hex),
      ]);
      const cs = await rpc<CenterStudent[]>('teacher_sheet_center_students', { p_circle: circleId, p_period: `${month}-01` });
      setCenter(cs.ok ? cs.data : []);
      if (!c.ok) return setError(c.message);
      if ('error' in parsed) return setError(parsed.error);
      setCtx(c.data);
      setSheet(parsed);
      setFile({ name: f.name, sha });
    } finally {
      setBusy(false);
    }
  }

  /** قبول اقتراح الذكاء أو التراجع عنه (يُعاد تفسير الصف بالقيمة المقبولة) */
  function acceptAi(id: string, value: string | null) {
    setFixes((m) => {
      const n = { ...m };
      if (value) n[id] = value;
      else delete n[id];
      return n;
    });
    setConfirmed(false);
  }

  /** اقتراح النظام أو الذكاء داخل خلية الجدول بلون مميز (ذهبي منقّط قبل القبول، ومصمت بعده) وزر موافقة */
  function fixChip(id: string) {
    const own = ownFixes.find((s) => s.id === id);
    const x = own ?? suggest?.find((s) => s.id === id);
    if (!x) return null;
    const accepted = fixes[id] === x.value;
    return (
      <span className={`mt-1 block rounded-lg border-2 px-2 py-1 text-right text-xs ${accepted ? 'border-gold bg-gold-soft' : 'border-dashed border-gold bg-white'}`}>
        <span className="block font-bold text-gold-700">{own ? 'اقتراح النظام' : '✨ اقتراح الذكاء الاصطناعي'}</span>
        <span className="block text-navy">«{x.from}» ← <b>«{x.value}»</b></span>
        {x.why ? <span className="block text-ink-muted">{x.why}</span> : null}
        {accepted ? (
          <span className="mt-1 flex items-center gap-2">
            <span className="font-bold text-navy">✓ مقبول</span>
            <button type="button" className="text-ink-muted underline" onClick={() => acceptAi(id, null)}>تراجع</button>
          </span>
        ) : (
          <button type="button" className={`${btnPrimary} mt-1 !px-3 !py-0.5 !text-xs`} onClick={() => acceptAi(id, x.value)}>
            موافقة
          </button>
        )}
      </span>
    );
  }

  async function askAi() {
    setBusy(true);
    setAiNote(null);
    try {
      const res = await fetch('/api/v1/ai/sheet-cell', { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ circle_id: circleId, cells: aiCells }) }).catch(() => null);
      const json = (await res?.json().catch(() => ({}))) as { suggestions?: { id: string; value: string; model: string; why?: string }[]; errors?: string[]; message_ar?: string };
      if (!res?.ok) return setAiNote(json.message_ar ?? 'تعذّر طلب الاقتراح');
      const byId = new Map(aiCells.map((c) => [c.id, c.text]));
      setSuggest((json.suggestions ?? []).map((x) => ({ ...x, from: byId.get(x.id) ?? '' })));
      const missed = aiCells.length - (json.suggestions?.length ?? 0);
      setAiNote([missed > 0 ? `${missed} خلية بلا اقتراح مقبول: تُصحَّح في الملف` : '', ...(json.errors ?? [])].filter(Boolean).join(' · ') || null);
    } finally {
      setBusy(false);
    }
  }

  /** D228: يُسجَّل كل طالب جديد (اسم مستخدم مؤقت، وحساب موقوف، وتسجيل في الحلقة من أول الشهر) ويُعاد معرّفه */
  async function createStudents(list: Evaluated[], centerId: string, failed: string[]): Promise<Map<string, string>> {
    const ids = new Map<string, string>();
    for (const e of list) {
      const st = e.student!;
      const u = await rpc<string>('next_temp_student_username', {});
      const made = u.ok
        ? await adminApi<{ student_id: string }>('/users', {
            kind: 'student', full_name: st.name, center_id: centerId, username: u.data, pending_identity: true,
            circle_id: circleId, start_date: `${month}-01`, ...(st.program ? { program: st.program } : {}),
          })
        : u;
      if (!made.ok) {
        failed.push(`«${st.name}»: ${made.message}`);
        continue;
      }
      ids.set(st.id, made.data.student_id);
    }
    return ids;
  }

  async function save() {
    if (!file || !sheet || !ctx) return;
    setBusy(true);
    setError(null);
    try {
      const failed: string[] = [];
      const ids = await createStudents(sendable.filter((e) => e.student?.id.startsWith(NEW)), ctx.center_id, failed);
      const made = ids.size;
      {
        for (const e of sendable.filter((x) => x.student?.id.startsWith(EX))) {
          const sid = e.student!.id.slice(EX.length);
          const ex = centerStudents.find((x) => x.id === sid);
          const r = await rpc<{ student_id: string }>('teacher_sheet_enroll_existing', {
            p_circle: circleId, p_student: sid, p_start: `${month}-01`, p_program: e.student!.program, p_transfer: !!ex?.other_circle,
          });
          if (!r.ok) {
            failed.push(`«${e.student!.name}»: ${r.message}`);
            continue;
          }
          ids.set(e.student!.id, sid);
        }
      }
      const pending = (id?: string) => !!id && (id.startsWith(NEW) || id.startsWith(EX)) && !ids.has(id);
      const toSave = sendable.filter((e) => !pending(e.payload?.student_id));
      const failNote = failed.length ? ` تعذّر تسجيل ${failed.length} فلم تُحفظ صفوفهم: ${failed.join('؛ ')}.` : '';
      if (!toSave.length) {
        setError(`لم يُحفظ شيء.${failNote}`);
        router.refresh();
        return;
      }
      const notRegistered = sendable.filter((e) => pending(e.payload?.student_id)).map((e) => ({ row: e.r.row, name: e.r.name, reason: 'تعذّر تسجيله في الحلقة' }));
      const lost = [...unsaved, ...notRegistered];
      const res = await rpc<{ applied: number; skipped: { row: number; reason: string }[] }>('import_teacher_month_sheet', {
        p_circle: circleId, p_period: `${month}-01`, p_file_sha256: file.sha, p_file_name: file.name.slice(0, 200),
        p_memorization_time: sheet.header.time,
        p_rows: toSave.map((e) => ({ ...e.payload!, name: e.r.name, student_id: ids.get(e.payload!.student_id) ?? e.payload!.student_id })),
        p_unsaved: lost,
      });
      if (!res.ok) return setError((res.row ? `الصف ${res.row}${(() => { const e = toSave.find((x) => x.r.row === res.row); return e ? ` («${e.r.name}»)` : ''; })()}: ` : '') + res.message + failNote + (made ? ` (سُجِّل ${ids.size} طالباً جديداً؛ يُربطون تلقائياً عند إعادة رفع الملف)` : ''));
      const perm = res.data.skipped.filter((s) => s.reason === 'progress_needs_permission');
      // تعديل D244 (مراجعة 2): المتوقف والمنقطع لا يُرصد لهم عمل من الملف، ويُذكر صفّهم
      const inactive = res.data.skipped.filter((s) => s.reason === 'enrollment_not_regular').map((s) => s.row);
      const sk = (perm.length ? `؛ وتُخطّيت الأجزاء والخطة لـ${perm.length} (بلا صلاحية)` : '')
        + (inactive.length ? `؛ ولم يُرصد عمل للمتوقفين والمنقطعين في الصفوف ${inactive.join('، ')}` : '');
      const nw = made ? `، منهم ${made} طالباً جديداً «بيانات ناقصة» (يُكمل رقم هويته من ملفه)` : '';
      setDone(`حُفظ ${res.data.applied} طالباً في سجلات شهر ${monthNo}${nw}${sk}.${lost.length ? ` ولم يُحفظ ${lost.length}: تبقى أسماؤهم في التقرير الشهري حتى يُستكملوا، فأعد رفع الملف بعد تصحيحه.` : ''}${failNote}`);
      setSheet(null);
      router.refresh();
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="space-y-4 rounded-2xl border border-line bg-white p-4 shadow-card">
      <div className={`flex flex-wrap items-end gap-3 ${initialFile ? 'hidden' : ''}`}>
        <label className="block">
          <span className="mb-1.5 block text-sm font-bold text-gold-700">رفع تقرير المعلم (Excel) لشهر {monthNo} :</span>
          <input type="file" accept=".xlsx,application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" className={inputCls} disabled={busy} onChange={(e) => void onFile(e.target.files?.[0])} />
        </label>
        {busy ? <span className="text-sm text-ink-muted">جارٍ العمل…</span> : null}
      </div>
      <p className="text-xs text-ink-muted">الملف كما عبّأه المعلم بنموذج الأكاديمية، بلا قالب ولا تحضير. يُقرأ على جهازك ويُعرض للمراجعة، ولا يُحفظ شيء قبل «حفظ».</p>
      {error ? <p role="alert" className="text-sm font-bold text-bad-fg">{error}</p> : null}
      {done ? <p className="text-sm font-bold text-ok-fg">{done}</p> : null}

      {preview && ctx ? (
        <div className="space-y-3">
          <div className="grid gap-x-8 gap-y-1 text-sm sm:grid-cols-3">
            {[
              ['الملف', file?.name],
              ['اسم المحفظ/ـة', preview.header.teacher],
              ['اسم المركز', preview.header.center],
              ['وقت التحفيظ', preview.header.time],
              ['عدد أيام الدوام', preview.header.working_days],
              ['خطة الشهر', preview.header.plan_month],
            ].map(([k, v]) => (
              <div key={String(k)}><span className="font-bold text-gold-700">{k} : </span><span className="font-bold text-navy">{v ?? DASH}</span></div>
            ))}
          </div>
          {approved ? <p role="alert" className="rounded-xl border border-bad-bd bg-bad-bg px-3 py-2 text-sm font-bold text-bad-fg">تقرير شهر {monthNo} لهذه الحلقة معتمد: لا يُعدَّل.</p> : null}
          {preview.headerIssues.length ? (
            <ul className="space-y-1 rounded-xl border border-warn-bd bg-warn-bg px-3 py-2 text-sm text-warn-fg">
              {preview.headerIssues.map((i) => <li key={i.message}>{i.message}</li>)}
            </ul>
          ) : null}
          {ctx.ai_enabled && aiCells.length ? (
            <div className="space-y-2 rounded-xl border border-line bg-gold-soft p-3 text-sm">
              <div className="flex flex-wrap items-center gap-3">
                <span className="font-bold text-navy">{aiCells.length} خلية لم يفهمها النظام أو تحتاج تأكيداً.</span>
                <button type="button" className={btnPrimary} disabled={busy} onClick={() => void askAi()}>اقتراح قراءتها بالذكاء الاصطناعي</button>
                <span className="text-xs text-ink-muted">يُرسل نص الخلية مع خلايا صفها (البرنامج والنطاق والصفحات) بلا أسماء، ولا يُطبَّق الاقتراح قبل قبوله.</span>
              </div>
              {suggest?.length ? (
                <div className="flex flex-wrap items-center gap-2">
                  <span className="text-navy">الاقتراحات معلَّمة بإطار ذهبي ✨ في خلاياها في الجدول أدناه.</span>
                  {suggest.some((x) => fixes[x.id] !== x.value) ? (
                    <button type="button" className={btnGhost} onClick={() => { setFixes((m) => ({ ...m, ...Object.fromEntries(suggest.map((x) => [x.id, x.value])) })); setConfirmed(false); }}>
                      موافقة على كل الاقتراحات ({suggest.filter((x) => fixes[x.id] !== x.value).length})
                    </button>
                  ) : null}
                </div>
              ) : null}
              {suggest?.length ? (
                <ul className="space-y-1">
                  {suggest.map((x) => (
                    <li key={x.id} className="flex flex-wrap items-center gap-2">
                      <label className="flex items-center gap-1">
                        <input type="checkbox" className="accent-gold" checked={fixes[x.id] === x.value}
                          onChange={(ev) => { setFixes((m) => { const n = { ...m }; if (ev.target.checked) n[x.id] = x.value; else delete n[x.id]; return n; }); setConfirmed(false); }} />
                        الصف {x.id.split(':')[0]} ({x.id.endsWith(':program') ? 'البرنامج' : x.id.endsWith(':from') ? 'من' : 'إلى'}): «{x.from}» ← «{x.value}»
                      </label>
                      {x.why ? <span className="text-xs text-navy">{x.why}</span> : null}
                      <span className="text-xs text-ink-muted">{x.model}</span>
                    </li>
                  ))}
                </ul>
              ) : null}
              {aiNote ? <p className="text-xs text-warn-fg">{aiNote}</p> : null}
            </div>
          ) : null}
          {unmatched.length ? (
            <div className="flex flex-wrap items-center gap-2 rounded-xl border border-gold/60 bg-gold-soft p-3 text-sm">
              <span className="font-bold text-navy">{unmatched.length} {unmatched.length === 1 ? 'صف' : 'صفوف'} بلا طالب مطابق في الحلقة</span>
              {toCreate.length ? (
                <button type="button" className={btnPrimary} disabled={busy} onClick={() => bulkCreate(true)}>
                  ➕ سجّلهم طلاباً جدداً ({toCreate.length})
                </button>
              ) : null}
              {creating.length ? (
                <button type="button" className={btnGhost} disabled={busy} onClick={() => bulkCreate(false)}>
                  تراجع عن تسجيل الجدد ({creating.length})
                </button>
              ) : null}
              <span className="text-xs text-ink-muted">المطابَقون تقريبياً لا يشملهم هذا: راجعهم صفاً صفاً.</span>
            </div>
          ) : null}
          <div className="flex flex-wrap items-center gap-2">
            {(['all', 'ok', 'warn', 'error', 'skip'] as const).map((k) => (
              <button key={k} type="button" onClick={() => setFilter(k)} className={`rounded-full border px-3 py-1 text-xs font-bold ${filter === k ? 'border-navy bg-navy text-white' : 'border-line bg-white text-navy'}`}>
                {k === 'all' ? `الكل (${rows.length})` : `${STATE[k].label} (${counts[k]})`}
              </button>
            ))}
          </div>
          <div className="overflow-x-auto">
            <table className="w-full min-w-[80rem] border-collapse">
              <thead>
                <tr>
                  {['الصف', 'الاسم في الملف', 'الطالب في الحلقة', 'البرنامج', 'من', 'إلى', 'الصفحات', 'المراجعة', 'الأجزاء', 'الحضور', 'الخطة', 'الملاحظات', 'الحالة'].map((h) => (
                    <th key={h} className={th}>{h}</th>
                  ))}
                </tr>
              </thead>
              <tbody>
                {shown.map((e, i) => {
                  const r = e.r;
                  const d = decisions[r.row] ?? {};
                  const [from, to] = rangeCells(r);
                  return (
                    <tr key={r.row} className={i % 2 ? 'bg-navy-50' : 'bg-white'}>
                      <td className={`${td} tabular-nums`}>{r.row}</td>
                      <td className={`${td} text-right font-bold`}>{r.name}{r.status ? <span className="block font-normal text-ink-muted">({r.status})</span> : null}</td>
                      <td className={`${td} text-right`}>
                        <select
                          className="w-48 rounded-lg border border-line bg-white px-2 py-1 text-xs text-navy"
                          value={d.existing ? EX + d.existing : d.create !== undefined ? NEW_OPTION : (d.student !== undefined ? d.student : r.match.kind === 'none' ? null : r.match.student.id) ?? ''}
                          onChange={(ev) => {
                            const v = ev.target.value;
                            decide(r.row, v === NEW_OPTION ? { student: null, create: r.name, existing: undefined } : v.startsWith(EX) ? { student: null, create: undefined, existing: v.slice(EX.length) } : { student: v || null, create: undefined, existing: undefined });
                          }}
                        >
                          <option value="">— اختر طالباً —</option>
                          {ctx.students.map((s) => <option key={s.id} value={s.id}>{s.name}</option>)}
                          {centerNear(r.name).length && r.match.kind !== 'exact' ? (
                            <optgroup label="موجود في المركز (يُسجَّل حسابه القائم)">
                              {centerNear(r.name).map((x) => (
                                <option key={x.id} value={EX + x.id}>📌 {x.name}{x.later ? ' (في هذه الحلقة)' : x.other_circle ? ` (في «${x.other_circle}»: يُنقل)` : ''}</option>
                              ))}
                            </optgroup>
                          ) : null}
                          {ctx.can_create_student && r.match.kind !== 'exact' ? <option value={NEW_OPTION}>➕ سجّله طالباً جديداً</option> : null}
                        </select>
                        {d.create !== undefined ? (
                          <input
                            className="mt-1 block w-48 rounded-lg border border-gold bg-gold-soft px-2 py-1 text-xs text-navy"
                            value={d.create}
                            maxLength={120}
                            aria-label="اسم الطالب الجديد"
                            onChange={(ev) => decide(r.row, { create: ev.target.value })}
                          />
                        ) : null}
                        {r.match.kind === 'none' && !d.existing && !d.student && centerNear(r.name).length ? centerNear(r.name).map((x) => (
                          <button type="button" className="mt-1 block rounded-lg border-2 border-dashed border-gold bg-gold-soft px-2 py-1 text-right text-xs font-bold text-navy"
                            key={x.id} onClick={() => decide(r.row, { student: null, create: undefined, existing: x.id })}>
                            📌 «{x.name}»{centerLabel(x)}
                          </button>
                        )) : null}
                        {r.match.kind === 'none' && r.match.suggestions.length > 0 && !d.student ? (
                          <span className="mt-1 block text-ink-muted">أقرب: {r.match.suggestions.map((s) => s.name).join('، ')}</span>
                        ) : null}
                        {e.student?.has_daily ? (
                          <span className="mt-1 flex flex-col gap-0.5">
                            {(['keep', 'file_total'] as const).map((m) => (
                              <label key={m} className="flex items-center gap-1"
                                title={m === 'keep' ? 'لا يُكتب من الملف شيء لهذا الطالب، ويبقى ما رصده المعلم يوماً بيوم' : 'أرقام الملف مجموع الشهر كله: يُضاف منها ما يزيد على الرصد اليومي فقط، فلا يتكرر'}>
                                <input type="radio" className="accent-gold" name={`mode-${r.row}`} checked={d.mode === m} onChange={() => decide(r.row, { mode: m })} />
                                {m === 'keep' ? 'أبقِ الرصد اليومي (لا يُكتب الملف)' : 'الملف إجمالي الشهر (يُضاف الفرق)'}
                              </label>
                            ))}
                          </span>
                        ) : null}
                      </td>
                      <td className={td}>
                        <select
                          className="w-28 rounded-lg border border-line bg-white px-2 py-1 text-xs text-navy"
                          value={d.program ?? ''}
                          onChange={(ev) => decide(r.row, { program: ev.target.value || undefined })}
                        >
                          <option value="">{r.program_text || 'كما في النظام'}</option>
                          {ctx.circle_programs.map((p) => <option key={p.code} value={p.code}>{p.name}</option>)}
                        </select>
                        {fixChip(`${r.row}:program`)}
                      </td>
                      <td className={td}>{from}{fixChip(`${r.row}:from`)}</td>
                      <td className={td}>{to}{fixChip(`${r.row}:to`)}</td>
                      <td className={`${td} tabular-nums`}>{num(r.pages)}</td>
                      <td className={`${td} tabular-nums`}>{num(r.review)}</td>
                      <td className={`${td} tabular-nums`}>{num(r.juz)}</td>
                      <td className={`${td} tabular-nums`}>{num(r.attendance)}</td>
                      <td className={`${td} tabular-nums`}>{num(r.plan)}</td>
                      <td className={`${td} text-right`}>{r.notes || DASH}</td>
                      <td className={`${td} text-right`}>
                        <Badge tone={STATE[e.state].tone}>{STATE[e.state].label}</Badge>
                        <ul className="mt-1 space-y-0.5">
                          {e.errors.map((x) => <li key={x} className="text-bad-fg">{x}</li>)}
                          {e.warns.map((x) => <li key={x} className="text-warn-fg">{x}</li>)}
                        </ul>
                        <label className="mt-1 flex items-center gap-1 text-ink-muted">
                          <input type="checkbox" className="accent-gold" checked={!!d.skip} onChange={(ev) => decide(r.row, { skip: ev.target.checked })} />
                          تخطَّ الصف
                        </label>
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
          <div className="space-y-2 rounded-xl border border-line bg-paper p-3">
            <p className="text-sm text-navy">
              يُحفظ <b>{sendable.length}</b> طالباً؛ و{counts.error} لا يُكتبون حتى يُحسموا، و{counts.skip} متخطَّون. كل طالب: عمل واحد لكل نوع بتاريخ آخر الشهر،
              وسطره في التقرير الشهري (مسودة يكملها المعلم)، وموضعه وأجزاؤه وخطة الشهر التالي. إعادة رفع الملف بعد تصحيحه تستبدل ما رُفع ولا تكرره.
            </p>
            {unsaved.length ? (
              <div className="space-y-2 rounded-xl border border-bad-bd bg-bad-bg p-3 text-sm">
                <p className="font-extrabold text-bad-fg">لن يُحفظوا ({unsaved.length})</p>
                <ul className="max-h-60 space-y-1 overflow-y-auto">
                  {unsaved.map((u) => (
                    <li key={u.row}><b className="text-navy">{u.name || DASH}</b> <span className="text-ink-muted">(الصف {u.row})</span>: <span className="text-bad-fg">{u.reason}</span></li>
                  ))}
                </ul>
                <label className="flex items-center gap-2 font-bold text-navy">
                  <input type="checkbox" className="h-4 w-4 accent-gold" checked={!needsAck} onChange={(ev) => setAck(ev.target.checked ? unsavedKey : '')} />
                  اطّلعت على القائمة، وأحفظ الباقين دونهم. تبقى أسماؤهم في التقرير الشهري حتى يُستكملوا
                </label>
              </div>
            ) : null}
            {needsConfirm ? (
              <label className="flex items-center gap-2 text-sm font-bold text-navy">
                <input type="checkbox" className="h-4 w-4 accent-gold" checked={confirmed} onChange={(ev) => setConfirmed(ev.target.checked)} />
                راجعت الصفوف التي تحتاج تأكيداً (الأصفر) وأؤكدها
              </label>
            ) : null}
            <button type="button" className={btnPrimary} disabled={busy || approved || !sendable.length || (needsConfirm && !confirmed) || needsAck} onClick={() => void save()}>
              حفظ {sendable.length} طالباً
            </button>
          </div>
        </div>
      ) : null}
    </div>
  );
}
