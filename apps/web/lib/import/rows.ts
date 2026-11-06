// قواعد صفوف الاستيراد (طلاب ومعلمون): نقية وقابلة للاختبار، وتتطابق مع قواعد Admin API.
import { E164_RE, PHONE_LOGIN_PREFIX, USERNAME_RE, normalizeUsername } from '@/lib/identity';

export type ImportKind = 'student' | 'teacher';
export const TEMPLATE_VERSION = 'sufraa-import-v1';
export const MAX_ROWS = 500;

export interface RawRow {
  rowNumber: number;
  full_name: string;
  username: string;
  gender: string;
  birth_date: string;
  email: string;
  /** spec/32 ب-2: اسم الحلقة (اختياري): يُسجَّل الطالب فيها أو يُعيَّن المعلم لها بعد إنشاء الحساب */
  circle?: string;
  /** تاريخ بداية التسجيل أو التكليف (اختياري) */
  start_date?: string;
}

export interface ValidRow {
  rowNumber: number;
  body: Record<string, unknown>;
  username: string;
  circle?: string;
  start_date?: string;
}
export interface RowIssue {
  rowNumber: number;
  messages: string[];
}

const GENDER_AR: Record<string, 'm' | 'f'> = { ذكر: 'm', أنثى: 'f', m: 'm', f: 'f' };

/** يتحقق من الصفوف ويحوّلها إلى أجسام طلبات Admin API، ويكشف التكرار داخل الملف نفسه. */
export function validateRows(kind: ImportKind, centerId: string, rows: RawRow[]): { valid: ValidRow[]; issues: RowIssue[] } {
  const valid: ValidRow[] = [];
  const issues: RowIssue[] = [];
  const seen = new Map<string, number>();
  const seenEmail = new Map<string, number>();

  for (const r of rows) {
    const msgs: string[] = [];
    const name = r.full_name.trim();
    const username = normalizeUsername(r.username);
    if (name.length < 2 || name.length > 120) msgs.push('الاسم الكامل مطلوب (2 إلى 120 حرفاً)');
    if (!USERNAME_RE.test(username)) msgs.push('اسم المستخدم: حروف لاتينية صغيرة وأرقام ونقطة وشرطة سفلية، 4 إلى 30');
    else if (username.startsWith(PHONE_LOGIN_PREFIX)) msgs.push('اسم المستخدم لا يبدأ بـ tel. (محجوز)');
    else if (seen.has(username)) msgs.push(`اسم المستخدم مكرر في الصف ${seen.get(username)}`);

    let gender: 'm' | 'f' | undefined;
    if (r.gender.trim()) {
      gender = GENDER_AR[r.gender.trim().toLowerCase()];
      if (!gender) msgs.push('الجنس: «ذكر» أو «أنثى»');
    }
    let birth: string | undefined;
    if (r.birth_date.trim()) {
      if (!/^\d{4}-\d{2}-\d{2}$/.test(r.birth_date.trim()) || Number.isNaN(Date.parse(r.birth_date.trim()))) msgs.push('تاريخ الميلاد بصيغة YYYY-MM-DD');
      else birth = r.birth_date.trim();
    }
    let email: string | undefined;
    if (kind === 'teacher' && r.email.trim()) {
      const e = r.email.trim().toLowerCase();
      if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(e)) msgs.push('البريد غير صالح');
      else if (seenEmail.has(e)) msgs.push(`البريد مكرر في الصف ${seenEmail.get(e)}`);
      else email = e;
    }

    const start = r.start_date?.trim() ?? '';
    if (start && (!/^\d{4}-\d{2}-\d{2}$/.test(start) || Number.isNaN(Date.parse(start)))) msgs.push('تاريخ البداية بصيغة YYYY-MM-DD');
    else if (start && !r.circle?.trim()) msgs.push('تاريخ البداية يحتاج اسم الحلقة');

    if (msgs.length) {
      issues.push({ rowNumber: r.rowNumber, messages: msgs });
      continue;
    }
    seen.set(username, r.rowNumber);
    if (email) seenEmail.set(email, r.rowNumber);
    valid.push({
      rowNumber: r.rowNumber,
      username,
      ...(r.circle?.trim() ? { circle: r.circle.trim() } : {}),
      ...(start ? { start_date: start } : {}),
      body:
        kind === 'student'
          ? { kind: 'student', full_name: name, username, center_id: centerId, ...(gender ? { gender } : {}), ...(birth ? { birth_date: birth } : {}) }
          : { kind: 'staff', full_name: name, username, membership_role: 'teacher', center_id: centerId, ...(gender ? { gender } : {}), ...(birth ? { birth_date: birth } : {}), ...(email ? { email } : {}) },
    });
  }
  return { valid, issues };
}

export { E164_RE };
