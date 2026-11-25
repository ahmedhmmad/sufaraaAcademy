// D170 (spec/69): مطابقة صفوف ملف المالك (رقم الهوية لكل معلم) بحسابات المعلمين، دون أي أثر جانبي (يُختبر وحده).
// المطابقة بالجوال (آخر 9 أرقام)، وإلا بالاسم الكامل المطبَّع، ويُفصل التشابه بالمركز. ما لا يُحسم يُعرض للمالك ولا يُمس.
import { isValidUsername } from '@/lib/identity';
import { normalizeNationalId } from './pii';

export interface FileRow {
  row: number;
  name: string;
  center?: string | null;
  phone?: string | null;
  national_id: string;
  /** حساب أكّده المالك لهذا الصف (حين يختلف الاسم في الملف عن الحساب) */
  account_id?: string | null;
}

export interface Candidate {
  id: string;
  full_name: string;
  phone: string | null;
  username: string | null;
  national_id_hash: string | null;
  centers: string[];
  global_role: boolean;
}

export type RowStatus =
  | 'ready' // يُطبَّق
  | 'already' // اسم مستخدمه رقم هويته من قبل
  | 'invalid_id'
  | 'duplicate_row' // الرقم نفسه في صف سابق للمعلم نفسه
  | 'unmatched'
  | 'ambiguous'
  | 'id_conflict' // الرقم لحسابين، أو حساب بأكثر من رقم
  | 'username_taken' // الرقم اسم مستخدم لحساب آخر
  | 'national_id_taken' // البصمة لحساب آخر
  | 'excluded_admin'; // له دور عام (D170)

export interface PlannedRow {
  row: number;
  name: string;
  center: string | null;
  status: RowStatus;
  method?: 'confirmed' | 'phone' | 'name' | 'name+center';
  account?: { id: string; full_name: string; old_username: string | null };
  username?: string;
  national_id?: string; // مطبَّع؛ لا يخرج في التقرير
  last4?: string;
}

const AR_DIGITS = /[٠-٩۰-۹]/g;

/** الأرقام العربية والفارسية إلى لاتينية. */
export function latinDigits(s: string): string {
  return s.replace(AR_DIGITS, (d) => String(d.charCodeAt(0) & 0xf));
}

/** آخر 9 أرقام من الجوال (يتجاوز البادئات 00970 و+970 و0)، أو null إن كان أقصر. */
export function phoneKey(phone: string | null | undefined): string | null {
  const d = latinDigits(phone ?? '').replace(/\D/g, '');
  return d.length >= 9 ? d.slice(-9) : null;
}

/** تطبيع الاسم العربي للمقارنة: بلا تشكيل ولا تطويل، والهمزات والتاء المربوطة والألف المقصورة موحَّدة. */
export function nameKey(name: string | null | undefined): string {
  return (name ?? '')
    .replace(/[ً-ْٰـ]/g, '')
    .replace(/[أإآٱ]/g, 'ا')
    .replace(/ة/g, 'ه')
    .replace(/ى/g, 'ي')
    .replace(/ؤ/g, 'و')
    .replace(/ئ/g, 'ي')
    .replace(/[^\p{L}\p{N}]+/gu, ' ')
    .trim()
    .replace(/\s+/g, ' ');
}

function centerMatches(fileCenter: string | null | undefined, centers: string[]): boolean {
  const f = nameKey(fileCenter).replace(/^مركز /, '');
  if (!f) return false;
  return centers.some((c) => {
    const k = nameKey(c).replace(/^مركز /, '');
    return k.includes(f) || f.includes(k);
  });
}

/** يطابق صفاً بحساب: الجوال أولاً، ثم الاسم، ثم الاسم مع المركز لفصل التشابه. */
export function matchRow(r: FileRow, cands: Candidate[]): { status: 'matched'; cand: Candidate; method: NonNullable<PlannedRow['method']> } | { status: 'unmatched' | 'ambiguous' } {
  // حساب أكّده المالك: يُستعمل وحده، ولا يُقبل إلا معلماً نشطاً من المرشحين
  if (r.account_id) {
    const c = cands.find((x) => x.id === r.account_id);
    return c ? { status: 'matched', cand: c, method: 'confirmed' } : { status: 'unmatched' };
  }
  const pk = phoneKey(r.phone);
  if (pk) {
    const byPhone = cands.filter((c) => phoneKey(c.phone) === pk);
    if (byPhone.length === 1) return { status: 'matched', cand: byPhone[0]!, method: 'phone' };
    if (byPhone.length > 1) {
      const narrowed = byPhone.filter((c) => nameKey(c.full_name) === nameKey(r.name));
      if (narrowed.length === 1) return { status: 'matched', cand: narrowed[0]!, method: 'phone' };
      return { status: 'ambiguous' };
    }
  }
  const nk = nameKey(r.name);
  if (!nk) return { status: 'unmatched' };
  const byName = cands.filter((c) => nameKey(c.full_name) === nk);
  if (byName.length === 1) return { status: 'matched', cand: byName[0]!, method: 'name' };
  if (byName.length > 1) {
    const inCenter = byName.filter((c) => centerMatches(r.center, c.centers));
    if (inCenter.length === 1) return { status: 'matched', cand: inCenter[0]!, method: 'name+center' };
    return { status: 'ambiguous' };
  }
  return { status: 'unmatched' };
}

/**
 * خطة التطبيق لكل صف. hash يحسب بصمة الرقم (hashNationalId)، وtaken ما في القاعدة من أسماء وبصمات.
 * الحساب الواحد يُطبَّق مرة (صفوفه الأخرى بالرقم نفسه duplicate_row)؛ وتعارض رقمين لحساب أو حسابين لرقم يوقف الكل.
 */
export function planRows(
  rows: FileRow[],
  cands: Candidate[],
  hash: (id: string) => string,
  taken: { usernames: Record<string, string>; hashes: Record<string, string> },
): PlannedRow[] {
  const out: PlannedRow[] = rows.map((r) => {
    const base = { row: r.row, name: r.name, center: r.center ?? null };
    let id: string | null = null;
    try {
      id = normalizeNationalId(latinDigits(r.national_id ?? ''));
    } catch {
      id = null;
    }
    const username = id?.toLowerCase();
    if (!id || !username || !isValidUsername(username)) return { ...base, status: 'invalid_id' as const };
    const m = matchRow(r, cands);
    if (m.status !== 'matched') return { ...base, status: m.status };
    const account = { id: m.cand.id, full_name: m.cand.full_name, old_username: m.cand.username };
    const planned: PlannedRow = { ...base, status: 'ready', method: m.method, account, username, national_id: id, last4: id.slice(-4) };
    if (m.cand.global_role) return { ...planned, status: 'excluded_admin' };
    if (m.cand.username === username) return { ...planned, status: 'already' };
    const u = taken.usernames[username];
    if (u && u !== m.cand.id) return { ...planned, status: 'username_taken' };
    const h = taken.hashes[hash(id)];
    if (h && h !== m.cand.id) return { ...planned, status: 'national_id_taken' };
    return planned;
  });

  // الحساب الواحد برقم واحد، والرقم الواحد لحساب واحد
  const idsByAccount = new Map<string, Set<string>>();
  const accountsById = new Map<string, Set<string>>();
  for (const p of out) {
    if (!p.account || !p.national_id) continue;
    (idsByAccount.get(p.account.id) ?? idsByAccount.set(p.account.id, new Set()).get(p.account.id)!).add(p.national_id);
    (accountsById.get(p.national_id) ?? accountsById.set(p.national_id, new Set()).get(p.national_id)!).add(p.account.id);
  }
  const seen = new Set<string>();
  for (const p of out) {
    if (!p.account || !p.national_id) continue;
    if (idsByAccount.get(p.account.id)!.size > 1 || accountsById.get(p.national_id)!.size > 1) {
      p.status = 'id_conflict';
      continue;
    }
    if (p.status !== 'ready' && p.status !== 'already') continue;
    if (seen.has(p.account.id)) p.status = 'duplicate_row';
    else seen.add(p.account.id);
  }
  return out;
}

/** ما يلزم لتطبيق صف واحد (يُحقن ليُختبر ترتيب الخطوات وحالات الفشل دون Auth ولا قاعدة). */
export interface ApplyDeps {
  /** فحص القاعدة الكامل بلا كتابة (admin_check_teacher_login) */
  check: () => Promise<{ error: string | null }>;
  getEmail: () => Promise<{ email: string | null; error: string | null }>;
  /** بريد الدخول الاصطناعي والكلمة الافتراضية */
  setAuth: () => Promise<{ error: string | null }>;
  restoreEmail: (email: string) => Promise<{ error: string | null }>;
  /** admin_apply_teacher_login (يعيد الفحص نفسه ثم يكتب) */
  apply: () => Promise<{ error: string | null }>;
  revokeSessions: () => Promise<{ error: string | null }>;
}

export type ApplyOutcome =
  | { status: 'applied'; sessions_revoked: boolean }
  | { status: 'failed'; stage: 'db_check' | 'auth_read' | 'auth_update'; error?: string; password_changed: false }
  // نادر: تغيّر شيء بين الفحص والتطبيق. الكلمة صارت الافتراضية ولا تُستعاد، فيُراجَع الحساب يدوياً
  | { status: 'needs_reconcile'; stage: 'db_apply'; error: string; password_changed: true; email_restored: boolean };

/**
 * D175: الفحص في القاعدة قبل أي تغيير في Auth، فلا تتغير كلمة حساب سترفضه القاعدة (الملاحظة 3).
 * وإن رُفض التطبيق بعد تغيير Auth: يُعاد البريد ويُتحقق من إعادته، ويُعلَّم الصف للمراجعة اليدوية.
 */
export async function applyTeacherRow(d: ApplyDeps): Promise<ApplyOutcome> {
  const checked = await d.check();
  if (checked.error) return { status: 'failed', stage: 'db_check', error: checked.error, password_changed: false };
  const current = await d.getEmail();
  if (current.error) return { status: 'failed', stage: 'auth_read', error: current.error, password_changed: false };
  const auth = await d.setAuth();
  if (auth.error) return { status: 'failed', stage: 'auth_update', error: auth.error, password_changed: false };
  const applied = await d.apply();
  if (applied.error) {
    const restored = current.email ? await d.restoreEmail(current.email) : { error: 'no_previous_email' };
    return { status: 'needs_reconcile', stage: 'db_apply', error: applied.error, password_changed: true, email_restored: !restored.error };
  }
  const revoked = await d.revokeSessions();
  return { status: 'applied', sessions_revoked: !revoked.error };
}
