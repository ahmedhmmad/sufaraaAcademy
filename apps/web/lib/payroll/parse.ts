// قراءة ملف رواتب المالك (D119): الأعمدة بالترتيب: المركز، القسم، الاسم، العمل، المبلغ، العملة، طريقة الصرف.
// صف العناوين (إن وُجد) يُتجاوز لأن مبلغه ليس رقماً. الملف لا يغادر الجهاز قبل المعاينة.

export type Frequency = 'monthly' | 'every_n' | 'per_graduate';
export interface PayRow {
  row: number;
  centerText: string;
  section: 'hifz' | 'course';
  name: string;
  job: string;
  amount: number;
  currency: string;
  frequency: Frequency;
  every_months: number | null;
  frequencyText: string;
  /** القيمة بالدولار (عمود ثامن اختياري) */
  usd_amount: number | null;
}

const AR_DIGITS = '٠١٢٣٤٥٦٧٨٩';
const toLatin = (s: string) => s.replace(/[٠-٩]/g, (d) => String(AR_DIGITS.indexOf(d)));
const WORD_NUM: Record<string, number> = { شهرين: 2, ثلاث: 3, ثلاثة: 3, اربع: 4, أربع: 4, اربعة: 4, أربعة: 4, ستة: 6, ست: 6 };

export function parseCurrency(t: string): string | null {
  const s = t.trim();
  if (/^[A-Za-z]{3}$/.test(s)) return s.toUpperCase();
  if (/شيكل|شيقل|₪/.test(s)) return 'ILS';
  if (/دولار|\$/.test(s)) return 'USD';
  if (/جنيه|جنية/.test(s)) return 'EGP';
  if (/دينار/.test(s)) return 'JOD';
  return null;
}

export function parseFrequency(t: string): { frequency: Frequency; every_months: number | null } | null {
  const s = toLatin(t.replace(/\s+/g, ' ').trim());
  if (/تخريج|تخرج/.test(s)) return { frequency: 'per_graduate', every_months: null };
  const m = s.match(/كل\s*(\d+)/);
  if (m) {
    const n = Number(m[1]);
    return n <= 1 ? { frequency: 'monthly', every_months: null } : { frequency: 'every_n', every_months: Math.min(n, 12) };
  }
  const w = Object.keys(WORD_NUM).find((k) => s.includes(k));
  if (w && /كل/.test(s)) return { frequency: 'every_n', every_months: WORD_NUM[w]! };
  if (/شهري|شهرياً|شهريا/.test(s)) return { frequency: 'monthly', every_months: null };
  return null;
}

export function frequencyLabel(f: string | null | undefined, every: number | null | undefined): string {
  if (f === 'every_n') return `كل ${every} أشهر`;
  if (f === 'per_graduate') return 'لكل تخريج';
  return 'شهرياً';
}

const cell = (v: unknown): string => {
  if (v == null) return '';
  if (typeof v === 'object') {
    const o = v as { richText?: { text: string }[]; result?: unknown; text?: string };
    if (o.richText) return o.richText.map((t) => t.text).join('');
    return String(o.result ?? o.text ?? '');
  }
  return String(v);
};

export async function parsePayFile(file: File): Promise<{ rows: PayRow[]; errors: string[] } | { error: string }> {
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
  const rows: PayRow[] = [];
  const errors: string[] = [];
  ws.eachRow({ includeEmpty: false }, (r, n) => {
    const v = [1, 2, 3, 4, 5, 6, 7, 8].map((i) => cell(r.getCell(i).value).replace(/\s+/g, ' ').trim());
    const amount = Number(toLatin(v[4] ?? '').replace(/[,،\s]/g, ''));
    if (!v[2] || !Number.isFinite(amount) || v[4] === '') return; // صف عناوين أو فارغ
    const section = /دور/.test(v[1] ?? '') ? 'course' : 'hifz';
    const currency = parseCurrency(v[5] ?? '');
    const freq = parseFrequency(v[6] ?? '');
    if (!v[0]) errors.push(`الصف ${n}: المركز فارغ`);
    else if (!currency) errors.push(`الصف ${n}: عملة غير مفهومة «${v[5]}»`);
    else if (!freq) errors.push(`الصف ${n}: طريقة صرف غير مفهومة «${v[6]}»`);
    else rows.push({ row: n, centerText: v[0]!, section, name: v[2]!, job: v[3] ?? '', amount, currency, frequency: freq.frequency, every_months: freq.every_months, frequencyText: v[6] ?? '', usd_amount: v[7] && Number.isFinite(Number(toLatin(v[7]).replace(/[$,،\s]/g, ''))) ? Number(toLatin(v[7]).replace(/[$,،\s]/g, '')) : null });
  });
  return { rows, errors };
}

/** تطبيع للمقارنة: الهمزات والتاء المربوطة والياء والمسافات، وحذف «مركز» و(الزهراء) وما بين قوسين */
export const normAr = (s: string) =>
  s.replace(/ـ/g, '').replace(/[أإآ]/g, 'ا').replace(/ة/g, 'ه').replace(/ى/g, 'ي').replace(/\s+/g, ' ').trim();

/** أقرب مركز في الموقع لاسم المركز في الملف (بعدد الكلمات المشتركة) */
export function guessCenter(text: string, centers: { id: string; name: string }[]): string {
  const words = (s: string) => new Set(normAr(s).replace(/[()]/g, ' ').split(' ').filter((w) => w.length > 1 && w !== 'مركز'));
  const t = words(text);
  const boys = /بنين|للبنين/.test(text);
  let best = '';
  let score = 0;
  for (const c of centers) {
    const cw = words(c.name);
    const common = [...t].filter((w) => cw.has(w)).length;
    let s = common - 0.1 * (cw.size - common); // التعادل: الأقل كلماتٍ زائدة («أم الدرداء» لا «فاطمة الزهراء أم الدرداء»)
    if (boys !== /بنين/.test(c.name)) s -= 0.5;
    if (s > score) { score = s; best = c.id; }
  }
  return score >= 0.8 ? best : '';
}
