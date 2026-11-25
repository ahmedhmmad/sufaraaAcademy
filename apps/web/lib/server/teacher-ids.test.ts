import { describe, expect, it } from 'vitest';
import { applyTeacherRow, latinDigits, matchRow, nameKey, phoneKey, planRows, type ApplyDeps, type Candidate, type FileRow } from './teacher-ids';

const cand = (o: Partial<Candidate> & { id: string; full_name: string }): Candidate => ({
  phone: null, username: null, national_id_hash: null, centers: [], global_role: false, ...o,
});
const hash = (id: string) => `h:${id}`;
const none = { usernames: {}, hashes: {} };

describe('التطبيع', () => {
  it('الأرقام العربية إلى لاتينية', () => expect(latinDigits('٤٠١٢٣٤٥٦٧')).toBe('401234567'));
  it('الجوال: آخر 9 أرقام بأي بادئة', () => {
    expect(phoneKey('+٩٧٠٥٩٩٦٩٥٩٨٤')).toBe('599695984');
    expect(phoneKey('0599695984')).toBe('599695984');
    expect(phoneKey('00970599695984')).toBe('599695984');
    expect(phoneKey('12345')).toBeNull();
  });
  it('الاسم: الهمزات والتاء المربوطة والمسافات', () => {
    expect(nameKey('أمل  جبر عبد اشتيوي')).toBe(nameKey('امل جبر عبد اشتيوي'));
    expect(nameKey('فاطمة')).toBe(nameKey('فاطمه'));
  });
});

describe('المطابقة', () => {
  const cands = [
    cand({ id: 'a', full_name: 'محمود عوض رزق الشافعي', phone: '+970599695984', centers: ['مركز أبو الدرداء'] }),
    cand({ id: 'b', full_name: 'محمد أحمد', centers: ['مركز الركيزة'] }),
    cand({ id: 'c', full_name: 'محمد احمد', centers: ['مركز أبو الدرداء'] }),
  ];
  it('بالجوال أولاً ولو اختلف الاسم', () => {
    expect(matchRow({ row: 2, name: 'اسم آخر', phone: '٠٥٩٩٦٩٥٩٨٤', national_id: '1' }, cands)).toMatchObject({ status: 'matched', method: 'phone', cand: { id: 'a' } });
  });
  it('بالاسم، والتشابه يُفصل بالمركز', () => {
    expect(matchRow({ row: 3, name: 'محمد أحمد', center: 'أبو الدرداء', national_id: '1' }, cands)).toMatchObject({ status: 'matched', method: 'name+center', cand: { id: 'c' } });
    expect(matchRow({ row: 4, name: 'محمد أحمد', center: 'مركز آخر', national_id: '1' }, cands)).toEqual({ status: 'ambiguous' });
  });
  it('حساب أكّده المالك يُقدَّم ولو اختلف الاسم والجوال، ولا يُقبل غير معلم مرشح', () => {
    expect(matchRow({ row: 6, name: 'إيمان', phone: '0599111111', national_id: '1', account_id: 'b' }, cands)).toMatchObject({ status: 'matched', method: 'confirmed', cand: { id: 'b' } });
    expect(matchRow({ row: 6, name: 'إيمان', national_id: '1', account_id: 'zz' }, cands)).toEqual({ status: 'unmatched' });
  });
  it('لا تطابق', () => expect(matchRow({ row: 5, name: 'غير موجود', national_id: '1' }, cands)).toEqual({ status: 'unmatched' }));
});

describe('الخطة', () => {
  const cands = [
    cand({ id: 'a', full_name: 'معلم أول', phone: '+970599000001' }),
    cand({ id: 'b', full_name: 'معلم ثان', phone: '+970599000002' }),
    cand({ id: 'adm', full_name: 'مدير', phone: '+970599000003', global_role: true }),
    cand({ id: 'd', full_name: 'معلم رابع', phone: '+970599000004', username: '400000004' }),
  ];
  const row = (r: number, phone: string, id: string, name = 'x'): FileRow => ({ row: r, name, phone, national_id: id });

  it('جاهز: اسم المستخدم = الرقم المطبَّع، وآخر 4', () => {
    const [p] = planRows([row(2, '0599000001', '٤٠٠ ٠٠٠ ٠٠١')], cands, hash, none);
    expect(p).toMatchObject({ status: 'ready', username: '400000001', last4: '0001', account: { id: 'a' } });
  });
  it('رقم غير صالح', () => expect(planRows([row(2, '0599000001', '12')], cands, hash, none)[0]!.status).toBe('invalid_id'));
  it('علامات الاتجاه الخفية حول الرقم لا تُبطله', () =>
    expect(planRows([row(2, '0599000001', '\u200f\u202a400000001\u202c\u200f')], cands, hash, none)[0]).toMatchObject({ status: 'ready', username: '400000001' }));
  it('الإدارة مستثناة', () => expect(planRows([row(2, '0599000003', '400000003')], cands, hash, none)[0]!.status).toBe('excluded_admin'));
  it('سبق التطبيق', () => expect(planRows([row(2, '0599000004', '400000004')], cands, hash, none)[0]!.status).toBe('already'));
  it('الرقم اسم مستخدم لحساب آخر، أو بصمته لحساب آخر', () => {
    expect(planRows([row(2, '0599000001', '400000001')], cands, hash, { usernames: { '400000001': 'zz' }, hashes: {} })[0]!.status).toBe('username_taken');
    expect(planRows([row(2, '0599000001', '400000001')], cands, hash, { usernames: {}, hashes: { 'h:400000001': 'zz' } })[0]!.status).toBe('national_id_taken');
  });
  it('المعلم في صفين بالرقم نفسه: يُطبَّق مرة', () => {
    const p = planRows([row(2, '0599000001', '400000001'), row(3, '0599000001', '400000001')], cands, hash, none);
    expect(p.map((x) => x.status)).toEqual(['ready', 'duplicate_row']);
  });
  it('حساب برقمين، أو رقم لحسابين: لا يُطبَّق أي منهما', () => {
    expect(planRows([row(2, '0599000001', '400000001'), row(3, '0599000001', '400000009')], cands, hash, none).map((x) => x.status)).toEqual(['id_conflict', 'id_conflict']);
    expect(planRows([row(2, '0599000001', '400000001'), row(3, '0599000002', '400000001')], cands, hash, none).map((x) => x.status)).toEqual(['id_conflict', 'id_conflict']);
  });
});

describe('تطبيق صف (D175): الفحص قبل Auth', () => {
  function deps(fail: Partial<Record<keyof ApplyDeps, string>> = {}) {
    const calls: string[] = [];
    const step = (name: keyof ApplyDeps) => async () => {
      calls.push(name);
      return { error: fail[name] ?? null };
    };
    const d: ApplyDeps = {
      check: step('check'),
      getEmail: async () => {
        calls.push('getEmail');
        return { email: 'old@x', error: fail.getEmail ?? null };
      },
      setAuth: step('setAuth'),
      restoreEmail: async (email) => {
        calls.push(`restoreEmail:${email}`);
        return { error: fail.restoreEmail ?? null };
      },
      apply: step('apply'),
      revokeSessions: step('revokeSessions'),
    };
    return { d, calls };
  }

  it('الصف السليم: فحص ثم Auth ثم القاعدة ثم الجلسات', async () => {
    const { d, calls } = deps();
    expect(await applyTeacherRow(d)).toEqual({ status: 'applied', sessions_revoked: true });
    expect(calls).toEqual(['check', 'getEmail', 'setAuth', 'apply', 'revokeSessions']);
  });

  it('رفض القاعدة في الفحص (كسحب دور المنفّذ): لا يُمس Auth ولا تتغير الكلمة', async () => {
    const { d, calls } = deps({ check: 'forbidden' });
    expect(await applyTeacherRow(d)).toEqual({ status: 'failed', stage: 'db_check', error: 'forbidden', password_changed: false });
    expect(calls).toEqual(['check']);
  });

  it('فشل Auth: لا كتابة في القاعدة', async () => {
    const { d, calls } = deps({ setAuth: 'boom' });
    expect((await applyTeacherRow(d)).status).toBe('failed');
    expect(calls).not.toContain('apply');
  });

  it('رفض بعد تغيير Auth: يُعاد البريد ويُتحقق، والصف للمراجعة', async () => {
    const { d, calls } = deps({ apply: 'conflict' });
    expect(await applyTeacherRow(d)).toEqual({
      status: 'needs_reconcile', stage: 'db_apply', error: 'conflict', password_changed: true, email_restored: true,
    });
    expect(calls).toContain('restoreEmail:old@x');
  });

  it('وإن فشلت إعادة البريد: تُذكر', async () => {
    const { d } = deps({ apply: 'conflict', restoreEmail: 'down' });
    expect(await applyTeacherRow(d)).toMatchObject({ status: 'needs_reconcile', email_restored: false });
  });
});
