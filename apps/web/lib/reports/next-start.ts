// نقطة البداية المقترحة لحفظ الطالب الجديد من سجله السابق (D106): الآية التالية لنهاية آخر نطاق مسجَّل،
// فلا يكتب المعلم السورة والآية من جديد، وله تغييرها. نقي وقابل للاختبار.
import { SURAHS } from '@/lib/quran';
import { parseNotesRange } from './notes-range';

export interface NextStart {
  surah: number;
  ayah: number;
  /** حفظ عكسي (من عمّ إلى الأول): بعد نهاية السورة تأتي السورة السابقة لا اللاحقة */
  descending: boolean;
  /** وصف ما بُني عليه الاقتراح، مثل «إلى الأحقاف 5» */
  after: string;
}

/**
 * الآية التالية بعد (سورة، آية).
 * الأمامي: الآية التالية، وبعد آخر السورة أول السورة التالية.
 * العكسي: الآية التالية داخل السورة نفسها، وبعد آخرها أول السورة السابقة.
 * null إن لم يبقَ ما يُحفظ (بعد الناس أماميّاً أو بعد الفاتحة عكسيّاً).
 */
export function nextAfter(surah: number, ayah: number, descending: boolean): { surah: number; ayah: number } | null {
  const s = SURAHS[surah - 1];
  if (!s || !Number.isInteger(ayah) || ayah < 1 || ayah > s.count) return null;
  if (ayah < s.count) return { surah, ayah: ayah + 1 };
  const next = descending ? surah - 1 : surah + 1;
  return SURAHS[next - 1] ? { surah: next, ayah: 1 } : null;
}

/** الاقتراح من ملاحظة تقرير سابق مكتوب فيها النطاق («من الفتح 24 إلى الأحقاف 5»)، أو null إن لم يُعرف موضع الانتهاء بدقة. */
export function nextStartFromNotes(notes: string | null | undefined): NextStart | null {
  const r = parseNotesRange(notes);
  if (!r || !r.toSurah || r.to.ayah === null || r.issues.length) return null;
  const n = nextAfter(r.toSurah.number, r.to.ayah, r.descending);
  return n ? { ...n, descending: r.descending, after: `إلى ${r.toSurah.name} ${r.to.ayah}` } : null;
}

/** «الأحقاف 6» للعرض */
export function describeStart(n: Pick<NextStart, 'surah' | 'ayah'>): string {
  return `${SURAHS[n.surah - 1]?.name ?? ''} ${n.ayah}`;
}
