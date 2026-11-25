import ExcelJS from 'exceljs';
import { describe, expect, it } from 'vitest';
import { quranIndex } from '@/lib/quran';
import { buildStudentsWorkbook, cellText, COLUMNS, DIRECTION_LABEL, inferFromNotes, parseStudentsGrid, planRows, type SheetMeta, type SheetStudent } from './students-sheet';

const meta: SheetMeta = { circle: { id: 'c1', name: 'حلقة أ', type: 'hifz' }, center: 'مركز أ', programs: [{ code: 'hifz', name: 'تحفيظ' }, { code: 'tathbeet', name: 'تثبيت' }] };
const student = (o: Partial<SheetStudent> = {}): SheetStudent => ({
  student_id: '51000000-0000-0000-0000-000000000001', full_name: 'طالب أول', national_id: '******1234', birth_date: '2014-03-25', gender: 'm',
  guardian_phone: '+970599000001', whatsapp: null, program: 'hifz', direction: 'asc', start_juz: 1, last_idx: null, memorized_juz: 1,
  plan_quarters: 40, can_progress: true, ...o,
});

describe('الاستنتاج من ملاحظات التقارير', () => {
  it('تصاعدي من الناس: أرقام السور تنقص مع الأشهر', () => {
    const r = inferFromNotes([
      { period: '2026-10-01', notes: 'من الناس 1 إلى الضحى 11' },
      { period: '2026-11-01', notes: 'من الليل 1 إلى الشمس 15' },
    ]);
    expect(r.direction).toBe('desc');
    expect(r.last_idx).toBe(quranIndex(91, 15));
  });
  it('تنازلي من الفاتحة: أرقام السور تزيد', () => {
    expect(inferFromNotes([{ period: '2026-10-01', notes: 'من البقرة 1 إلى آل عمران 20' }]).direction).toBe('asc');
  });
  it('صيغة «آخر ما وصل إليه» تعطي الموضع، والاتجاه يحتاج تأكيداً إن لم يُستنتج', () => {
    const r = inferFromNotes([{ period: '2026-10-01', notes: 'المنهج: حفظ · آخر ما وصل إليه: القيامة 19 · الأجزاء المحفوظة: 1' }]);
    expect(r.last_idx).toBe(quranIndex(75, 19));
    expect(r.direction).toBeNull();
    expect(r.reasons.join(' ')).toContain('لا يُستنتج الاتجاه');
  });
  it('موضع بلا آية يُذكر للإكمال', () => {
    const r = inferFromNotes([{ period: '2026-10-01', notes: 'من الضحى 1 إلى الشمس' }]);
    expect(r.last_idx).toBeNull();
    expect(r.last_surah).toBe(91);
    expect(r.reasons.join(' ')).toContain('بلا رقم آية');
  });
});

/** القالب ثم قراءته كما يقرؤه المتصفح */
async function roundTrip(rows: SheetStudent[], edit?: (ws: ExcelJS.Worksheet) => void) {
  const wb = buildStudentsWorkbook(ExcelJS, meta, rows, new Map());
  const buf = await wb.xlsx.writeBuffer();
  const back = new ExcelJS.Workbook();
  await back.xlsx.load(buf);
  const ws = back.getWorksheet('بيانات الطلاب')!;
  edit?.(ws);
  const grid: string[][] = [];
  for (let r = 1; r <= ws.rowCount; r++) {
    const row: string[] = [];
    for (let c = 1; c <= COLUMNS.length; c++) row.push(cellText(ws.getRow(r).getCell(c).value));
    grid.push(row);
  }
  return { ws, back, parsed: parseStudentsGrid(grid) };
}

describe('القالب والقراءة', () => {
  it('يحمل التعليمات والقوائم المنسدلة والمعرّف المخفي، ويُقرأ كما هو', async () => {
    const { ws, back, parsed } = await roundTrip([student()]);
    expect(back.getWorksheet('تعليمات')).toBeTruthy();
    expect(ws.getColumn(1).hidden).toBe(true);
    expect(ws.getCell(4, 6).dataValidation?.type).toBe('list');
    if ('error' in parsed) throw new Error(parsed.error);
    expect(parsed.rows).toHaveLength(1);
    expect(parsed.rows[0]!.cells.direction).toBe(DIRECTION_LABEL.asc);
    expect(parsed.rows[0]!.cells.guardian_phone).toBe('00970599000001');
    // بلا تعديل: لا تغيير ولا خطأ
    const [p] = planRows(parsed.rows, [student()], meta);
    expect(p).toMatchObject({ errors: [], changes: [], student: null, progress: null, national_id: null });
  });
  it('ملف آخر بلا عمود الاسم: رسالة واضحة', () => {
    expect(parseStudentsGrid([['أ', 'ب'], ['1', '2']])).toHaveProperty('error');
  });
});

describe('المقارنة والتحقق', () => {
  const cells = async (set: Record<number, string>) => {
    const { parsed } = await roundTrip([student()], (ws) => {
      for (const [col, v] of Object.entries(set)) ws.getCell(4, Number(col)).value = v;
    });
    if ('error' in parsed) throw new Error(parsed.error);
    return parsed.rows;
  };
  const col = (k: string) => COLUMNS.findIndex((c) => c.key === k) + 1;

  it('تغيير الاتجاه والبداية وآخر موضع: قبل/بعد ومعاملات save_student_progress', async () => {
    const rows = await cells({ [col('direction')]: DIRECTION_LABEL.desc, [col('start_juz')]: '30', [col('last_surah')]: 'النبأ', [col('last_ayah')]: '40' });
    const [p] = planRows(rows, [student()], meta);
    expect(p!.errors).toEqual([]);
    expect(p!.progress).toEqual({ p_student: student().student_id, p_direction: 'desc', p_start_juz: 30, p_last_idx: quranIndex(78, 40) });
    expect(p!.changes.map((c) => c.field)).toEqual(['اتجاه الحفظ', 'جزء البداية', 'آخر موضع']);
    expect(p!.student).toBeNull();
  });
  it('تغيير البيانات: save_student بالمتغيّر وحده، والهوية المقنَّعة بلا تغيير', async () => {
    const rows = await cells({ [col('full_name')]: 'طالب أول معدَّل', [col('memorized_juz')]: '٣', [col('plan_pages')]: '12.5' });
    const [p] = planRows(rows, [student()], meta);
    expect(p!.errors).toEqual([]);
    expect(p!.student).toMatchObject({ p_full_name: 'طالب أول معدَّل', p_memorized_juz: 3, p_plan_quarters: 50, p_birth_date: null, p_whatsapp: null });
    expect(p!.national_id).toBeNull();
  });
  it('الأخطاء تمنع حفظ الصف كله', async () => {
    const rows = await cells({ [col('last_surah')]: 'البقرة', [col('last_ayah')]: '300', [col('gender')]: 'ولد', [col('birth_date')]: '2099-01-01' });
    const [p] = planRows(rows, [student()], meta);
    expect(p!.errors.join(' | ')).toContain('خارج سورة البقرة');
    expect(p!.errors.join(' | ')).toContain('الجنس');
    expect(p!.errors.join(' | ')).toContain('تاريخ الميلاد');
    expect(p!.student).toBeNull();
    expect(p!.progress).toBeNull();
  });
  it('من لا يملك تعديل الحفظ: تُتجاهل أعمدته', async () => {
    const rows = await cells({ [col('direction')]: DIRECTION_LABEL.desc });
    expect(planRows(rows, [student({ can_progress: false })], meta)[0]!.progress).toBeNull();
  });
  it('صف لطالب ليس في الحلقة، أو مكرر', async () => {
    const rows = await cells({});
    expect(planRows(rows, [], meta)[0]!.errors[0]).toContain('ليس في هذه الحلقة');
    expect(planRows([rows[0]!, { ...rows[0]!, row: 9 }], [student()], meta)[1]!.errors[0]).toContain('مكرر');
  });
  it('هوية كاملة جديدة تُحفظ، وجوال بصيغة 05', async () => {
    const rows = await cells({ [col('national_id')]: '401234567', [col('whatsapp')]: '0599111222' });
    const [p] = planRows(rows, [student()], meta);
    expect(p!.national_id).toBe('401234567');
    expect(p!.student).toMatchObject({ p_whatsapp: '+970599111222' });
  });
});

describe('تنبيهات لا تمنع الحفظ، والاتجاه المستنتج', () => {
  const col = (k: string) => COLUMNS.findIndex((c) => c.key === k) + 1;
  it('سورة بلا آية: تنبيه، ويُحفظ باقي الصف بلا الموضع', async () => {
    const { parsed } = await roundTrip([student()], (ws) => {
      ws.getCell(4, col('last_surah')).value = 'النبأ';
      ws.getCell(4, col('last_ayah')).value = '';
      ws.getCell(4, col('full_name')).value = 'طالب أول معدَّل';
    });
    if ('error' in parsed) throw new Error(parsed.error);
    const [p] = planRows(parsed.rows, [student()], meta);
    expect(p!.errors).toEqual([]);
    expect(p!.warnings[0]).toContain('حتى تُكتب الآية');
    expect(p!.student).toMatchObject({ p_full_name: 'طالب أول معدَّل' });
    expect(p!.progress).toBeNull();
  });
  it('الاتجاه في النظام افتراضي يخالف التقارير: يُعبَّأ المستنتج وجزء بدايته، ويُذكر الاثنان', async () => {
    const infer = new Map([[student().student_id, inferFromNotes([{ period: '2026-10-01', notes: 'من الناس 1 إلى الضحى 11' }])]]);
    const wb = buildStudentsWorkbook(ExcelJS, meta, [student()], infer);
    const ws = wb.getWorksheet('بيانات الطلاب')!;
    expect(ws.getCell(4, col('direction')).value).toBe(DIRECTION_LABEL.desc);
    expect(ws.getCell(4, col('start_juz')).value).toBe(30);
    expect(String(ws.getCell(4, col('review')).value)).toContain('والتقارير تشير إلى');
  });
});
