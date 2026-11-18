// «سجل متابعة الطلاب (قسم الدورات)» كما يرسله المعلم (D122): ترويسة بتسميات («اسم المعلم:»، «تاريخ بدء الدورة»…) وقيمها
// بجانبها، ثم جدول الطلاب. يُقرأ بلا قالب: كل تسمية تُطلب بنصها، والقيمة أول خلية غير فارغة بعدها في الصف نفسه.

export interface FollowupHeader {
  teacher: string;
  course: string;
  center: string;
  start_date: string | null;
  curriculum: string;
  time_text: string;
  weekdays: number[];
  lessons_done: string;
  meetings_count: string;
}
export interface FollowupRow { row: number; name: string; birth_date: string | null; birth_text: string; attendance: number | null; absence: number | null; surah: string }

const norm = (s: string) => s.replace(/[أإآ]/g, 'ا').replace(/ة/g, 'ه').replace(/ى/g, 'ي').replace(/\s+/g, ' ').trim();
const AR = '٠١٢٣٤٥٦٧٨٩';
const latin = (s: string) => s.replace(/[٠-٩]/g, (d) => String(AR.indexOf(d)));

// أسماء الأيام ← ISO (الاثنين 1 … الأحد 7)
const DAYS: [RegExp, number][] = [[/اثنين|الاثنين/, 1], [/ثلاثاء/, 2], [/اربعاء|أربعاء/, 3], [/خميس/, 4], [/جمعه|جمعة/, 5], [/سبت/, 6], [/احد|أحد/, 7]];
export function parseWeekdays(t: string): number[] {
  const s = norm(t);
  return DAYS.filter(([re]) => re.test(s)).map(([, d]) => d).sort((a, b) => a - b);
}

/** تاريخ كامل بصيغة ISO، أو null لسنة وحدها أو نص غير مفهوم */
export function isoDate(t: string): string | null {
  const s = latin(t.trim());
  let m = /^(\d{4})-(\d{2})-(\d{2})/.exec(s);
  if (m) return `${m[1]}-${m[2]}-${m[3]}`;
  m = /^(\d{1,2})[/.-](\d{1,2})[/.-](\d{4})$/.exec(s);
  if (m) return `${m[3]}-${m[2]!.padStart(2, '0')}-${m[1]!.padStart(2, '0')}`;
  return null;
}

const num = (t: string): number | null => {
  const s = latin(t.trim());
  return /^\d{1,2}$/.test(s) ? Number(s) : null;
};

/** grid: صفوف الورقة نصوصاً (التواريخ ISO)، والصف الأول رقمه 1 */
export function parseFollowupGrid(grid: string[][]): { header: FollowupHeader; rows: FollowupRow[] } | { error: string } {
  const after = (re: RegExp): string => {
    for (const row of grid) {
      const i = row.findIndex((c) => re.test(norm(c)));
      if (i >= 0) return row.slice(i + 1).find((c) => c.trim() && !/:$/.test(c.trim()))?.trim() ?? '';
    }
    return '';
  };
  const headRow = grid.findIndex((r) => r.some((c) => /اسم الطالب/.test(c)));
  if (headRow < 0) return { error: 'لا يوجد في الملف جدول بعمود «اسم الطالب»: هل هو سجل متابعة الدورة؟' };
  const head = grid[headRow]!.map(norm);
  const col = (re: RegExp) => head.findIndex((c) => re.test(c));
  const cName = col(/اسم الطالب/);
  const cBirth = col(/الميلاد/);
  const cAtt = col(/ايام الحضور/);
  const cAbs = col(/ايام الغياب/);
  const cSurah = col(/سوره/);
  const rows: FollowupRow[] = [];
  for (let r = headRow + 1; r < grid.length; r++) {
    const g = grid[r]!;
    const name = (g[cName] ?? '').replace(/\s+/g, ' ').trim();
    if (!name) continue;
    if (/خاص بالمعلم|المشرف/.test(name)) break;
    const birth = cBirth >= 0 ? (g[cBirth] ?? '').trim() : '';
    rows.push({
      row: r + 1,
      name,
      birth_date: isoDate(birth),
      birth_text: birth,
      attendance: cAtt >= 0 ? num(g[cAtt] ?? '') : null,
      absence: cAbs >= 0 ? num(g[cAbs] ?? '') : null,
      surah: cSurah >= 0 ? (g[cSurah] ?? '').trim() : '',
    });
  }
  const schedule = after(/^موعد الدوره/);
  return {
    header: {
      teacher: after(/^اسم المعلم/),
      course: after(/^اسم الدوره/),
      center: after(/^اسم المركز/),
      start_date: isoDate(after(/(بدء|بدايه) الدوره/)),
      curriculum: after(/^الكتاب المقرر/),
      time_text: after(/^(مده|وقت) الدوره/),
      weekdays: parseWeekdays(schedule),
      lessons_done: after(/^الدروس المنجزه/),
      meetings_count: latin(after(/^عدد اللقاءات/)),
    },
    rows,
  };
}

const cellText = (v: unknown): string => {
  if (v == null) return '';
  if (v instanceof Date) return v.toISOString().slice(0, 10);
  if (typeof v === 'object') {
    const o = v as { richText?: { text: string }[]; result?: unknown; text?: string };
    if (o.richText) return o.richText.map((t) => t.text).join('');
    if (o.result instanceof Date) return o.result.toISOString().slice(0, 10);
    return String(o.result ?? o.text ?? '');
  }
  return String(v);
};

export async function parseFollowupFile(file: File) {
  if (file.size > 5 * 1024 * 1024) return { error: 'الملف أكبر من 5 ميغابايت' };
  const ExcelJS = (await import('exceljs')).default;
  const wb = new ExcelJS.Workbook();
  try {
    await wb.xlsx.load(await file.arrayBuffer());
  } catch {
    return { error: 'تعذّرت قراءة الملف: تأكد أنه ملف Excel (.xlsx) سليم' };
  }
  const ws = wb.worksheets[0];
  if (!ws) return { error: 'الملف بلا أوراق' };
  const grid: string[][] = [];
  for (let r = 1; r <= Math.min(ws.rowCount, 300); r++) {
    const row: string[] = [];
    for (let c = 1; c <= Math.min(ws.columnCount, 30); c++) row.push(cellText(ws.getRow(r).getCell(c).value));
    grid.push(row);
  }
  return parseFollowupGrid(grid);
}
