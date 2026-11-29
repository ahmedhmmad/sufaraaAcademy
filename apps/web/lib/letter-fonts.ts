// خطوط نص الكتاب (D218، spec/88): قائمة ثابتة من الخطوط العربية الحرة (OFL-1.1، من حزم Fontsource 5.3.0)، ملفاتها في
// public/fonts/letter (عربي ولاتيني، عادي وعريض). المحرّر يحمّلها من الموقع، وورقة الـPDF تضمّنها data URI فتُطبع كما تُرى.
// الخط الرسمي (Times New Roman/Amiri) هو الافتراضي ولا يُحفظ له مفتاح.

export const LETTER_FONTS = {
  tajawal: { label: 'تجوال (خط الهوية)', family: 'LT Tajawal' },
  naskh: { label: 'نسخ', family: 'LT Naskh' },
  kufi: { label: 'كوفي', family: 'LT Kufi' },
  cairo: { label: 'القاهرة', family: 'LT Cairo' },
} as const;
export type LetterFontKey = keyof typeof LETTER_FONTS;

const RANGES = {
  arabic: 'U+0600-06FF,U+0750-077F,U+0870-088E,U+0890-0891,U+0897-08E1,U+08E3-08FF,U+200C-200E,U+2010-2011,U+204F,U+2E41,U+FB50-FDFF,U+FE70-FE74,U+FE76-FEFC,U+102E0-102FB,U+10E60-10E7E,U+10EC2-10EC4,U+10EFC-10EFF,U+1EE00-1EE03,U+1EE05-1EE1F,U+1EE21-1EE22,U+1EE24,U+1EE27,U+1EE29-1EE32,U+1EE34-1EE37,U+1EE39,U+1EE3B,U+1EE42,U+1EE47,U+1EE49,U+1EE4B,U+1EE4D-1EE4F,U+1EE51-1EE52,U+1EE54,U+1EE57,U+1EE59,U+1EE5B,U+1EE5D,U+1EE5F,U+1EE61-1EE62,U+1EE64,U+1EE67-1EE6A,U+1EE6C-1EE72,U+1EE74-1EE77,U+1EE79-1EE7C,U+1EE7E,U+1EE80-1EE89,U+1EE8B-1EE9B,U+1EEA1-1EEA3,U+1EEA5-1EEA9,U+1EEAB-1EEBB,U+1EEF0-1EEF1',
  latin: 'U+0000-00FF,U+0131,U+0152-0153,U+02BB-02BC,U+02C6,U+02DA,U+02DC,U+0304,U+0308,U+0329,U+2000-206F,U+20AC,U+2122,U+2191,U+2193,U+2212,U+2215,U+FEFF,U+FFFD',
} as const;

/** ملفات الخط: [المجموعة، الوزن، اسم الملف] */
export function letterFontFiles(key: LetterFontKey): { subset: 'arabic' | 'latin'; weight: 400 | 700; file: string }[] {
  return (['arabic', 'latin'] as const).flatMap((subset) => ([400, 700] as const).map((weight) => ({ subset, weight, file: `${key}-${subset}-${weight}.woff2` })));
}

/** قواعد @font-face للخطوط المطلوبة؛ src يُعطى رابط الملف (المحرّر) أو data URI (الـPDF) */
export function letterFontFaceCss(keys: Iterable<LetterFontKey>, src: (file: string) => string): string {
  const out: string[] = [];
  for (const key of new Set(keys)) {
    if (!Object.hasOwn(LETTER_FONTS, key)) continue;
    for (const f of letterFontFiles(key))
      out.push(`@font-face { font-family: '${LETTER_FONTS[key].family}'; font-weight: ${f.weight}; font-display: block; src: url(${src(f.file)}) format('woff2'); unicode-range: ${RANGES[f.subset]}; }`);
  }
  return out.join('\n');
}

/** صنف الخط في الطباعة والمحرّر: الخط المختار ثم الرسمي احتياطاً */
export function letterFontCss(): string {
  return Object.entries(LETTER_FONTS)
    .map(([k, v]) => `.lt-f-${k} { font-family: '${v.family}', 'Times New Roman', Amiri, serif; }`)
    .join('\n');
}
