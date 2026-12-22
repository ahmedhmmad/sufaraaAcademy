// كشف بيانات طلاب الحلقة (D194): الأعمدة والصيغ، والهوية المفكوكة، والرجوع إلى آخر 4 أرقام، ورفض الحلقة غير المقروءة
import { describe, expect, it, vi } from 'vitest';
import type { SupabaseClient } from '@supabase/supabase-js';
import type { MeFull } from '@/lib/me';

const ADMIN = vi.hoisted(() => ({ data: [] as unknown[], error: null as { message: string } | null }));
vi.mock('./admin-client', () => ({ createAdminClient: () => ({ rpc: async () => ADMIN }) }));
vi.mock('@/app/(app)/attendance/parts', () => ({ monthOf: () => ({}) }));
vi.mock('@/lib/supabase/server', () => ({ inViewAs: async () => false }));
vi.mock('./pii', () => ({ decryptPii: (t: string) => t.replace('v1:', '') }));

import { REPORT_TABLES } from './report-tables';

const CIRCLE = '11111111-1111-4111-8111-111111111111';
const me = { profile: { id: 'actor' } } as unknown as MeFull;
const row = (o: object) => ({
  profile_id: 'p1', name: 'أحمد', program: 'تحفيظ', national_id_last4: '4321', birth_date: '2012-03-09', guardian_phone: '+201039162430',
  memorized_juz: 7, completed_quran: false, joined_at: '2024-09-01', direction: 'desc', last_idx: null, plan_quarters: 8,
  ahkam_courses: ['الأحكام'], other_courses: true, enrolled_courses: ['القراءة العربية'], ...o,
});
const fake = (roster: unknown, rpcError: { message: string } | null = null) =>
  ({
    from: () => ({ select: () => ({ eq: () => ({ maybeSingle: async () => ({ data: { id: CIRCLE, name: 'حلقة الفجر', type: 'hifz', centers: { name: 'مركز أ' } } }) }) }) }),
    rpc: async () => ({ data: roster, error: rpcError }),
  }) as unknown as SupabaseClient;

describe('students-roster', () => {
  it('يبني الصف بالصيغ المعتمدة (00…، اتجاه، دورات مجموعة)', async () => {
    ADMIN.data = [{ person: 'p1', token: 'v1:1234554321' }];
    const r = await REPORT_TABLES['students-roster']!(fake([row({})]), me, { circle: CIRCLE });
    const cells = r!.sections[0]!.rows[0]!;
    expect(cells[1]).toBe('أحمد');
    expect(cells[3]).toBe('1234554321');
    expect(cells[5]).toBe('00201039162430');
    expect(cells[6]).toBe('7 أجزاء');
    expect(cells[8]).toBe('من الناس إلى الفاتحة');
    expect(cells[11]).toBe('الأحكام، أخرى، القراءة العربية');
    expect(r!.landscape).toBe(true);
  });
  it('يرجع إلى آخر 4 أرقام إن تعذّر الفك', async () => {
    ADMIN.data = [];
    const r = await REPORT_TABLES['students-roster']!(fake([row({})]), me, { circle: CIRCLE });
    expect(r!.sections[0]!.rows[0]![3]).toBe('4321');
  });
  it('يرفض الحلقة غير المقروءة والمعرّف الفاسد', async () => {
    expect(await REPORT_TABLES['students-roster']!(fake([], { message: 'forbidden' }), me, { circle: CIRCLE })).toBeNull();
    expect(await REPORT_TABLES['students-roster']!(fake([]), me, { circle: 'x' })).toBeNull();
  });
});
