// تحليل «ملاحظات المعلم» المنظَّمة في التقارير القديمة المستوردة (D104): تُنقل بياناتها إلى أعمدتها الخاصة بدل بقائها نصاً.
// الصيغة: «من الفتح 24 إلى الأحقاف 5 · الحفظ بالكامل: 5 · أيام الحضور: 11 · أيام الغياب: 2 · بقية الملاحظة».
// ما لا يطابق يبقى ملاحظة كما هو، وما طابق بخطأ (سورة غير معروفة، آية ناقصة أو خارج السورة) يُعاد في issues ليصححه المعلم.
import { SURAHS, type Surah } from '@/lib/quran';

export interface RangeEnd {
  surah: string;
  ayah: number | null;
}

export interface NotesRange {
  from: RangeEnd;
  to: RangeEnd;
  /** النص المتبقي من الملاحظة بعد نقل بياناتها إلى أعمدتها */
  rest: string;
  /** أخطاء النطاق ليصححها المعلم */
  issues: string[];
  /** نطاق صفحات كتاب القراءة العربية بدل السور */
  readingPages: { from: number; to: number } | null;
  attendance: number | null;
  absence: number | null;
  memorized: number | null;
  pages: number | null;
  /** اتجاه الحفظ المستنتج من النطاق: تنازلي إن كانت سورة البداية بعد سورة النهاية في المصحف (من عمّ إلى الأول) */
  descending: boolean;
  /** رقم سورة النهاية (للحفظ المستنتج) */
  toSurah: Surah | null;
  /** «المنهج» في تقارير نموذج المعلمين (تشرين الأول): يُعرض في عمود البرنامج */
  curriculum: string | null;
}

/** توحيد الإملاء للمطابقة: بلا تشكيل ولا «سورة»، والهمزات والياء والتاء المربوطة. */
function norm(s: string): string {
  return s
    .replace(/[ً-ٰٟـ]/g, '')
    .replace(/^سورة\s+/, '')
    .replace(/[أإآٱ]/g, 'ا')
    .replace(/ى/g, 'ي')
    .replace(/ة/g, 'ه')
    .replace(/\s+/g, ' ')
    .trim();
}

const BY_NAME = new Map(SURAHS.map((s) => [norm(s.name), s]));
for (const [alias, canonical] of [['الانشقاق', 'الإنشقاق'], ['الاحقاف', 'الأحقاف']] as const) {
  const s = BY_NAME.get(norm(canonical));
  if (s) BY_NAME.set(norm(alias), s);
}

/** «تمت/كاملة» بعد اسم السورة: وصل آخرها (D173، إصلاح آلي آمن) */
const DONE_RE = /\s*(تمت|تم|كاملة|كامله|كاملا|كاملاً)$/;

function end(text: string, ayahOptional = false): { end: RangeEnd; issue: string | null; surah: Surah | null } {
  // الآية بين قوسين («الناس(1)»، «الزمر( 88)»): تُقرأ رقماً (D173)
  const raw = text.trim().replace(/\(\s*(\d{1,3})\s*\)/g, ' $1').trim();
  const done = DONE_RE.test(raw);
  const m = raw.replace(DONE_RE, '').match(/^(.*?)\s*(\d{1,3})?$/);
  // فاصل قبل الآية («البقرة - 255»، «البقرة، آية 5»): يُحذف (D173)
  let name = (m?.[1] ?? '').trim().replace(/[\s\-–،,:]*(?:الآية|آية)?[\s\-–،,:]*$/, '').trim();
  // الاسم مكرراً («الزمر الزمر») خطأ كتابة: يُقرأ مرة واحدة (D173)
  const words = name.split(/\s+/);
  if (words.length === 2 && norm(words[0]!) === norm(words[1]!)) name = words[0]!;
  const s = BY_NAME.get(norm(name)) ?? null;
  const ayah = m?.[2] ? Number(m[2]) : done && s ? s.count : null;
  if (!s) return { end: { surah: name, ayah }, issue: `سورة غير معروفة: «${name}»`, surah: null };
  if (ayah === null) return { end: { surah: s.name, ayah: null }, issue: ayahOptional ? null : `رقم الآية ناقص بعد «${s.name}»`, surah: s };
  if (ayah < 1 || ayah > s.count) return { end: { surah: s.name, ayah }, issue: `الآية ${ayah} خارج سورة ${s.name} (آياتها ${s.count})`, surah: s };
  return { end: { surah: s.name, ayah }, issue: null, surah: s };
}

const num = (s: string): number | null => {
  const m = s.match(/\d+/);
  return m ? Number(m[0]) : null;
};

export function parseNotesRange(notes: string | null | undefined): NotesRange | null {
  const text = (notes ?? '').replace(/\s+/g, ' ').trim();
  if (!text) return null;
  const out: NotesRange = {
    from: { surah: '', ayah: null }, to: { surah: '', ayah: null }, rest: '', issues: [], readingPages: null,
    attendance: null, absence: null, memorized: null, pages: null, descending: false, toSurah: null, curriculum: null,
  };
  const rest: string[] = [];
  let found = false;
  for (const raw of text.split('·')) {
    const seg = raw.trim();
    if (!seg) continue;
    let m: RegExpMatchArray | null;
    if ((m = seg.match(/^الحفظ بالكامل\s*:\s*(.+)$/))) { out.memorized = num(m[1]!); found = found || out.memorized !== null; continue; }
    if ((m = seg.match(/^أيام الحضور\s*:\s*(.+)$/))) { out.attendance = num(m[1]!); found = found || out.attendance !== null; continue; }
    if ((m = seg.match(/^أيام الغياب\s*:\s*(.+)$/))) { out.absence = num(m[1]!); found = found || out.absence !== null; continue; }
    if ((m = seg.match(/^الصفحات\s*:\s*(.+)$/))) { out.pages = num(m[1]!); found = found || out.pages !== null; continue; }
    if (/^الصفحات\s*\(كما في التقرير\)/.test(seg)) { found = true; continue; }
    // صيغة نموذج تقرير المعلمين المستورد (أكتوبر 2026): «المنهج: حفظ · آخر ما وصل إليه: القيامة 19 · الأجزاء المحفوظة: 1 · العمر: 12»
    if ((m = seg.match(/^الأجزاء المحفوظة\s*:\s*(.+)$/))) { out.memorized = num(m[1]!); found = found || out.memorized !== null; continue; }
    if ((m = seg.match(/^المنهج\s*:\s*(.+)$/))) { out.curriculum = m[1]!.trim(); found = true; continue; }
    if ((m = seg.match(/^آخر ما وصل إليه\s*:\s*(.+)$/))) {
      // «تمت/كاملة» بعد اسم السورة: وصل آخرها
      const v = m[1]!.trim();
      const done = /\s*(تمت|تم|كاملة|كامله)$/.test(v);
      const r = end(v.replace(/\s*(تمت|تم|كاملة|كامله)$/, ''), true);
      if (r.surah) {
        out.to = done ? { surah: r.surah.name, ayah: r.surah.count } : r.end;
        out.toSurah = r.surah;
        found = true;
        continue;
      }
      // ليس سورة («تلاوة جزء عم»، «مراجعة القاعدة»): يبقى ملاحظة
    }
    if ((m = seg.match(/^الموضع\s*:\s*من\s+(.+?)\s*[-–]\s*(.+)$/))) {
      const a = end(m[1]!, true);
      const b = end(m[2]!, true);
      out.from = a.end; out.to = b.end; out.toSurah = b.surah;
      out.descending = !!(a.surah && b.surah && a.surah.number > b.surah.number);
      out.issues.push(...[a.issue, b.issue].filter((x): x is string => !!x));
      found = true;
      continue;
    }
    if ((m = seg.match(/^من\s+(.+?)\s+إلى\s+(.+)$/))) {
      const l = m[1]!.trim();
      const r = m[2]!.replace(/\(كتاب القراءة\)/, '').trim();
      const pa = l.match(/^صفحة\s*(\d+)$/);
      const pb = r.match(/^صفحة\s*(\d+)$/);
      if (/^\*+$/.test(l) && /^\*+$/.test(r)) { found = true; continue; } // «من * إلى *»: لا نطاق
      if (pa && pb) {
        out.readingPages = { from: Number(pa[1]), to: Number(pb[1]) };
        found = true;
        continue;
      }
      const a = end(l);
      const b = end(r);
      out.from = a.end; out.to = b.end; out.toSurah = b.surah;
      out.descending = !!(a.surah && b.surah && a.surah.number > b.surah.number);
      out.issues.push(...[a.issue, b.issue].filter((x): x is string => !!x));
      found = true;
      continue;
    }
    rest.push(seg);
  }
  if (!found) return null;
  out.rest = rest.join(' · ');
  return out;
}

export function formatEnd(e: RangeEnd): string {
  return e.surah ? (e.ayah === null ? e.surah : `${e.surah} ${e.ayah}`) : '';
}

/** الجزء التقريبي لآية (توزيع خطي لصفحات السورة؛ دقيق لحدود السور ومقبول داخلها) */
function juzOf(s: Surah, ayah: number | null): number {
  const a = ayah ?? s.count;
  const page = s.startPage + Math.round(((a - 1) / Math.max(1, s.count)) * (s.endPage - s.startPage));
  return page <= 21 ? 1 : Math.min(30, Math.floor((page - 2) / 20) + 1);
}

/**
 * «الحفظ بالكامل» المستنتج من موضع الوصول واتجاه الحفظ: كم جزءاً أتمّ الطالب.
 * الأمامي (من الجزء الأول): الأجزاء قبل جزء الوصول. العكسي (من عمّ إلى الأول): الأجزاء بعد جزء الوصول.
 */
export function derivedMemorizedJuz(r: NotesRange): number | null {
  if (!r.toSurah) return null;
  const j = juzOf(r.toSurah, r.to.ayah);
  // نطاق داخل سورة واحدة، أو بلا بداية، لا يدل على الاتجاه: في جزء عمّ لا يُفترض أنه أتمّ 29 جزءاً
  if (j === 30 && (!r.from.surah || r.from.surah === r.to.surah)) return null;
  return r.descending ? 30 - j : j - 1;
}

/** السورة من اسمها بالإملاء المتقارب نفسه (ملف بيانات الطلاب، D173)؛ null إن لم تُعرف */
export function surahFromName(name: string | null | undefined): Surah | null {
  if (!name) return null;
  return BY_NAME.get(norm(String(name).replace(/^\d+\s*[.\-]\s*/, ''))) ?? null;
}
