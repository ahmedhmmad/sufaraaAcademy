// قوالب Excel لاستيراد أعمال الطلاب وحضور المعلمين (في المتصفح). الملف لا يغادر الجهاز قبل التحقق من شكله.
import { MAX_ROWS, TEMPLATE_VERSION } from './rows';
import { ATTENDANCE_STATUS_LABELS, WORK_KIND_LABELS, type RawWorkRow, type WorkImportKind } from './work-rows';

const DATA = 'البيانات';
const HELP = 'تعليمات';
const META = 'meta';
const COLS: Record<WorkImportKind, string[]> = {
  student_work: ['اسم المستخدم للطالب', 'الحلقة', 'التاريخ', 'النوع', 'المقدار (صفحات)', 'ملاحظة'],
  teacher_attendance: ['اسم المستخدم للمعلم', 'التاريخ', 'الحالة'],
  monthly_summary: ['الحلقة', 'الشهر (YYYY-MM)', 'الدروس المنجزة', 'عدد اللقاءات'],
  circle_dates: ['الحلقة أو الدورة', 'تاريخ البداية', 'تاريخ النهاية المتوقع', 'المعلم/ـة (اختياري)'],
};

async function excel() {
  return (await import('exceljs')).default;
}

export async function buildWorkTemplate(kind: WorkImportKind) {
  const ExcelJS = await excel();
  const wb = new ExcelJS.Workbook();
  const ws = wb.addWorksheet(DATA, { views: [{ rightToLeft: true }] });
  ws.columns = COLS[kind].map((header) => ({ header, width: 22 }));
  ws.getRow(1).font = { bold: true };
  const listCol = kind === 'student_work' ? 'D' : 'C';
  const labels = kind === 'student_work' ? WORK_KIND_LABELS : ATTENDANCE_STATUS_LABELS;
  const dateCol = kind === 'student_work' ? 'C' : 'B';
  for (let r = 2; r <= MAX_ROWS + 1; r++) {
    if (kind === 'circle_dates') {
      ws.getCell(`B${r}`).numFmt = '@';
      ws.getCell(`C${r}`).numFmt = '@';
      continue;
    }
    if (kind !== 'monthly_summary') ws.getCell(`${listCol}${r}`).dataValidation = { type: 'list', allowBlank: true, formulae: [`"${labels.join(',')}"`] };
    ws.getCell(`${dateCol}${r}`).numFmt = '@';
  }
  const help = wb.addWorksheet(HELP, { views: [{ rightToLeft: true }] });
  const lines =
    kind === 'circle_dates'
      ? [
          'استيراد تاريخي البداية والنهاية المتوقعة للحلقات والدورات (من ملفات التقارير السابقة)',
          `ابدأ من الصف 2 في ورقة «${DATA}»، بحد أقصى ${MAX_ROWS} صف. صف واحد لكل حلقة أو دورة.`,
          'الاسم كما هو في النظام (للمركز المختار)؛ وإن اختلف فاكتب اسم المعلم/ـة كاملاً فتُطابَق حلقته الوحيدة في أي مركز. التاريخ بصيغة YYYY-MM-DD مثل 2026-04-12؛ يكفي أحد التاريخين.',
          'الخانة الفارغة لا تمسح تاريخاً مسجَّلاً. يظهر التاريخان في كشف الحلقات والدورات القائمة.',
          'يتطلب الاستيراد صلاحية إدارة الحلقات في المركز. يُرفض الملف كله إن وُجد فيه صف خاطئ.',
        ]
      : kind === 'monthly_summary'
      ? [
          'استيراد ملخص التقرير الشهري (الدروس المنجزة وعدد اللقاءات) للأشهر السابقة',
          `ابدأ من الصف 2 في ورقة «${DATA}»، بحد أقصى ${MAX_ROWS} صف. صف واحد لكل حلقة وشهر.`,
          'الحلقة كما هي في النظام تماماً (للمركز المختار). الشهر بصيغة YYYY-MM مثل 2026-04.',
          'الدروس المنجزة نص حتى 1000 حرف، وعدد اللقاءات رقم من 0 إلى 31؛ يكفي أحدهما.',
          'إن لم يكن للحلقة تقرير في ذلك الشهر يُنشأ لها مسودة؛ وتقرير معتمد لا يُعدَّل فيُرفض صفّه.',
          'إعادة رفع الملف نفسه آمنة: تُكتب القيم نفسها. يتطلب الاستيراد صلاحية إدارة الحلقات في المركز وجلسة موثَّقة بخطوتين.',
          'يُرفض الملف كله إن وُجد فيه صف خاطئ: صحّح وأعد الرفع.',
        ]
      : kind === 'student_work'
      ? [
          'استيراد أعمال الطلاب (سجلات سابقة)',
          `ابدأ من الصف 2 في ورقة «${DATA}»، بحد أقصى ${MAX_ROWS} صف.`,
          'اسم المستخدم والحلقة كما هما في النظام تماماً (للمركز المختار).',
          'التاريخ: YYYY-MM-DD، ويجب أن يكون يوماً مجدولاً للحلقة وطالبها مسجَّل فيها.',
          'المقدار بالصفحات رقم موجب، الكسور مقبولة (0.25 أو 0.5 أو 1 ...). النوع من القائمة.',
          'يتطلب الاستيراد صلاحية «تسجيل الأعمال للأيام السابقة» وجلسة موثَّقة بخطوتين.',
          'يُرفض الملف كله إن وُجد فيه صف خاطئ: صحّح وأعد الرفع.',
        ]
      : [
          'استيراد حضور المعلمين (تصحيح تاريخي)',
          `ابدأ من الصف 2 في ورقة «${DATA}»، بحد أقصى ${MAX_ROWS} صف.`,
          'الحالة من القائمة: حاضر أو غائب أو معذور. التاريخ YYYY-MM-DD ولا يكون مستقبلياً.',
          'لا يُكتب فوق حضور مسجَّل لنفس المعلم واليوم.',
          'يتطلب الاستيراد صلاحية تصحيح حضور المعلمين وجلسة موثَّقة بخطوتين.',
        ];
  lines.forEach((l) => help.addRow([l]));
  help.getColumn(1).width = 100;
  const meta = wb.addWorksheet(META);
  meta.addRow([TEMPLATE_VERSION, kind]);
  meta.state = 'hidden';
  return wb;
}

function cellText(v: unknown): string {
  if (v == null) return '';
  if (v instanceof Date) return v.toISOString().slice(0, 10);
  if (typeof v === 'object') {
    const o = v as { text?: unknown; result?: unknown; richText?: { text: string }[] };
    if (o.richText) return o.richText.map((t) => t.text).join('').trim();
    if (o.text != null) return String(o.text).trim();
    if (o.result != null) return String(o.result).trim();
  }
  return String(v).trim();
}

export async function sha256Hex(buffer: ArrayBuffer): Promise<string> {
  const digest = await crypto.subtle.digest('SHA-256', buffer);
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

export async function parseWorkWorkbook(file: File, kind: WorkImportKind): Promise<{ rows: RawWorkRow[]; sha256: string } | { error: string }> {
  if (file.size > 5 * 1024 * 1024) return { error: 'الملف أكبر من 5 ميغابايت' };
  const ExcelJS = await excel();
  const wb = new ExcelJS.Workbook();
  const buffer = await file.arrayBuffer();
  try {
    await wb.xlsx.load(buffer);
  } catch {
    return { error: 'تعذّرت قراءة الملف: تأكد أنه ملف Excel (.xlsx) سليم' };
  }
  const meta = wb.getWorksheet(META);
  if (!meta || cellText(meta.getCell('A1').value) !== TEMPLATE_VERSION) return { error: 'الملف ليس من قالب النظام أو إصداره قديم: نزّل القالب من جديد' };
  if (cellText(meta.getCell('B1').value) !== kind) return { error: 'نوع القالب لا يطابق ما اخترته' };
  const ws = wb.getWorksheet(DATA);
  if (!ws) return { error: `لا توجد ورقة «${DATA}»` };
  const header = COLS[kind].map((_, i) => cellText(ws.getRow(1).getCell(i + 1).value));
  if (header.join('|') !== COLS[kind].join('|')) return { error: 'أسماء الأعمدة تغيّرت: استخدم القالب كما نُزِّل' };

  const rows: RawWorkRow[] = [];
  for (let r = 2; r <= ws.rowCount; r++) {
    const cells = COLS[kind].map((_, i) => cellText(ws.getRow(r).getCell(i + 1).value));
    if (cells.every((c) => !c)) continue;
    rows.push({ rowNumber: r, cells });
  }
  if (!rows.length) return { error: 'لا صفوف في الملف' };
  if (rows.length > MAX_ROWS) return { error: `الحد الأقصى ${MAX_ROWS} صف في الملف الواحد` };
  return { rows, sha256: await sha256Hex(buffer) };
}
