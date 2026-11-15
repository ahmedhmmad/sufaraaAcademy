// اقتراح رمز المركز من اسمه (D100): تحويل عربي ← لاتيني بالهيكل الصامت للكلمات، ثم يضيف الخادم رقماً أكبر عند التكرار.
const LETTERS: Record<string, string> = {
  ا: '', أ: '', إ: '', آ: '', ٱ: '', ب: 'B', ت: 'T', ث: 'TH', ج: 'J', ح: 'H', خ: 'KH', د: 'D', ذ: 'DH', ر: 'R', ز: 'Z',
  س: 'S', ش: 'SH', ص: 'S', ض: 'D', ط: 'T', ظ: 'Z', ع: 'A', غ: 'GH', ف: 'F', ق: 'Q', ك: 'K', ل: 'L', م: 'M', ن: 'N',
  ه: 'H', ة: '', و: 'W', ؤ: 'W', ي: 'Y', ى: 'Y', ئ: 'Y', ء: '',
};
// الألف بأشكالها لا تُكتب (حرف مدّ)، فيبقى الهيكل الصامت قصيراً ومقروءاً
// كلمات لا تميّز المركز
const STOP = new Set(['مركز', 'مراكز', 'حلقة', 'حلقات', 'دار', 'من', 'في', 'و', 'ال', 'أكاديمية', 'الأكاديمية', 'سفراء', 'القرآن', 'الكريم']);
const WORD_MAX = 4;
const WORDS_MAX = 2;

function toLatin(word: string): string {
  const w = word.replace(/^ال/, '').replace(/[ً-ٰٟـ]/g, '');
  let out = '';
  for (const ch of w) {
    const digit = '٠١٢٣٤٥٦٧٨٩'.indexOf(ch);
    if (digit >= 0) out += String(digit);
    else if (/[A-Za-z0-9]/.test(ch)) out += ch.toUpperCase();
    else out += LETTERS[ch] ?? '';
  }
  return out;
}

/** أساس الرمز المقترح من اسم المركز: أول كلمتين مميزتين، لكل منهما حتى 4 أحرف، تفصل بينهما شرطة. */
export function centerCodeBase(name: string): string {
  const words = name
    .split(/[\s\-_/،,.]+/)
    .map((w) => w.trim())
    .filter((w) => w && !STOP.has(w) && !STOP.has(w.replace(/^ال/, '')));
  const parts = words.map(toLatin).filter(Boolean).slice(0, WORDS_MAX).map((p) => p.slice(0, WORD_MAX));
  return parts.join('-');
}
