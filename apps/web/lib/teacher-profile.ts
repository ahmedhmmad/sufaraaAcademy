// D277: فحص نموذج «بياناتي» قبل الإرسال: كل الأخطاء دفعة واحدة، ولكل حقل سبب الخطأ وكيف يُصلَح (لا «البيانات غير صالحة»).
import { normalizePhone } from './phone';

export type ProfileField =
  | 'full_name' | 'phone' | 'whatsapp' | 'birth_date' | 'residence' | 'qualification' | 'specialization'
  | 'quran_memorized_parts' | 'quran_mastered_parts' | 'tajweed_courses' | 'quran_ijazat';

export type ProfileErrors = Partial<Record<ProfileField, string>>;

export const FIELD_TITLE: Record<ProfileField, string> = {
  full_name: 'الاسم الكامل', phone: 'رقم الجوال', whatsapp: 'رقم الواتساب', birth_date: 'تاريخ الميلاد', residence: 'المدينة الحالية',
  qualification: 'المؤهل العلمي', specialization: 'التخصص', quran_memorized_parts: 'الأجزاء المحفوظة', quran_mastered_parts: 'الأجزاء المثبتة',
  tajweed_courses: 'دورات الأحكام والتجويد', quran_ijazat: 'الإجازات القرآنية',
};

const DIGITS = '٠١٢٣٤٥٦٧٨٩';
const latin = (s: string) => s.replace(/[٠-٩]/g, (d) => String(DIGITS.indexOf(d)));

/** سبب رفض الرقم بالتحديد، أو null إن كان صالحاً */
export function phoneProblem(raw: string, label: string): string | null {
  const s = latin(raw.trim());
  if (!s) return `${label} مطلوب. اكتبه مثل 0599123456 أو 00970599123456`;
  if (/[^\d+\s\-().]/.test(s)) return `${label} فيه حروف أو رموز. اكتب الأرقام فقط، مثل 0599123456`;
  if (normalizePhone(s).ok) return null;
  const digits = s.replace(/\D/g, '');
  if (digits.startsWith('05') && digits.length !== 10) return `${label} ${digits.length < 10 ? 'ناقص' : 'زائد'}: كتبت ${digits.length} رقماً، والرقم الذي يبدأ بـ05 يتكون من 10 أرقام، مثل 0599123456`;
  if (digits.startsWith('01') && digits.length !== 11) return `${label} ${digits.length < 11 ? 'ناقص' : 'زائد'}: كتبت ${digits.length} رقماً، والرقم المصري الذي يبدأ بـ01 يتكون من 11 رقماً، مثل 01012345678`;
  return `${label} غير مفهوم. إن كان من خارج فلسطين ومصر فاكتبه برمز الدولة، مثل 00962791234567`;
}

/** الصيغة التي ستُحفظ، ليتحقق المعلم من رمز الدولة: 00970599123456 */
export function savedPhonePreview(raw: string): string | null {
  const r = normalizePhone(raw);
  return r.ok && r.value ? `00${r.value.slice(1)}` : null;
}

export function parsePairs(text: string): [string, string | null][] {
  return text.split('\n').map((l) => l.trim()).filter(Boolean).map((l) => {
    const [a, b] = l.split('|').map((x) => x.trim());
    return [a || (b ?? ''), a ? b || null : null];
  });
}

const MAX: [ProfileField, number][] = [['residence', 200], ['qualification', 300], ['specialization', 200], ['tajweed_courses', 4000], ['quran_ijazat', 4000]];

/** get: قيمة الحقل كما كتبها المعلم. today: YYYY-MM-DD */
export function checkTeacherProfile(get: (k: string) => string, today: string): { errors: ProfileErrors; args: Record<string, unknown> } {
  const v = (k: string) => get(k).trim();
  const errors: ProfileErrors = {};
  const name = v('full_name');
  if (!name) errors.full_name = 'الاسم الكامل مطلوب. اكتب اسمك كما تريده في التقارير والشهادات';
  else if (name.length < 2 || name.length > 120) errors.full_name = 'الاسم الكامل يجب أن يكون بين حرفين و120 حرفاً';

  const phoneError = phoneProblem(v('phone'), 'رقم الجوال');
  if (phoneError) errors.phone = phoneError;
  const waError = phoneProblem(v('whatsapp'), 'رقم الواتساب');
  if (waError) errors.whatsapp = waError;

  const birth = v('birth_date');
  if (birth && birth >= today) errors.birth_date = 'تاريخ الميلاد في المستقبل أو هو تاريخ اليوم. صحّح السنة';
  else if (birth && birth < '1920-01-01') errors.birth_date = 'سنة الميلاد قبل 1920. تأكد من كتابتها بأربعة أرقام، مثل 1990';

  for (const k of ['quran_memorized_parts', 'quran_mastered_parts'] as const) {
    if (v(k) && !/^([0-9]|[12][0-9]|30)$/.test(latin(v(k)))) errors[k] = `${FIELD_TITLE[k]}: اكتب عدداً صحيحاً من 0 إلى 30`;
  }
  for (const [k, max] of MAX) {
    if (v(k).length > max) errors[k] = `${FIELD_TITLE[k]}: النص طويل (${v(k).length} حرفاً)، والحد ${max} حرف. اختصره`;
  }

  const phone = normalizePhone(v('phone'));
  const whatsapp = normalizePhone(v('whatsapp'));
  const num = (k: string) => (v(k) ? Number(latin(v(k))) : null);
  return {
    errors,
    args: {
      p_full_name: name,
      p_phone: phone.ok ? phone.value : null,
      p_whatsapp: whatsapp.ok ? whatsapp.value : null,
      p_birth_date: birth || null,
      p_marital_status: v('marital_status') || null,
      p_residence: v('residence') || null,
      p_qualification: v('qualification') || null,
      p_specialization: v('specialization') || null,
      p_quran_memorized_parts: num('quran_memorized_parts'),
      p_quran_mastered_parts: num('quran_mastered_parts'),
      p_full_quran_mastered: get('full_quran_mastered') === 'on',
      p_tajweed_courses: parsePairs(v('tajweed_courses')).map(([courseName, issuer]) => ({ courseName, issuer })),
      p_quran_ijazat: parsePairs(v('quran_ijazat')).map(([title, sanad]) => ({ title, sanad })),
    },
  };
}
