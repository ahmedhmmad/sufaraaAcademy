import { describe, expect, it } from 'vitest';
import { academyRoles, buildStaffRows, countAr, filtersFromParams, filterStaff, initials, matchesNeed, matchesRole, NO_FILTERS, sortStaff, staffHref, studentsOf } from './staff-directory';

const p = (full_name: string, extra: object = {}) => ({ full_name, username: full_name, email: null, phone: null, active: true, ...extra });
const A = { id: 'ca', name: 'النور' };
const B = { id: 'cb', name: 'الهدى' };
const rows = buildStaffRows({
  members: [
    { user_id: 'u1', role: 'teacher', centers: A, profiles: p('أحمد سالم', { phone: '+970591' }) },
    { user_id: 'u1', role: 'center_supervisor', centers: B, profiles: p('أحمد سالم', { phone: '+970591' }) },
    { user_id: 'u2', role: 'teacher', centers: B, profiles: p('ليلى حسن') },
    { user_id: 'u4', role: 'teacher', centers: A, profiles: p('عمر ناصر') },
  ],
  globals: [
    { user_id: 'u3', role: 'secretary', profiles: p('هند صالح', { username: 'hind' }) },
    { user_id: 'u4', role: 'hifz_supervisor', profiles: p('عمر ناصر') },
  ],
  accounts: [{ id: 'u5', ...p('ريم بلا مركز', { active: false }) }, { id: 'u1', ...p('أحمد سالم') }],
  teaching: [
    { user_id: 'u1', circle_id: 'k2', circles: { name: 'دورة الفاتحة', type: 'course' } },
    { user_id: 'u1', circle_id: 'k1', circles: { name: 'حلقة عاصم', type: 'hifz' } },
    { user_id: 'u4', circle_id: 'k9', circles: null },
  ],
  enrollments: [{ circle_id: 'k1' }, { circle_id: 'k1' }, { circle_id: 'k2' }],
  kinds: { u1: ['hifz', 'course'], u2: ['hifz'] },
});
const row = (id: string) => rows.find((r) => r.id === id)!;
const ids = (f: object) => filterStaff(rows, { ...NO_FILTERS, ...f }).map((r) => r.id).sort();

describe('شاشة الطاقم (spec/138)', () => {
  it('كل شخص صف واحد: العضويات والمناصب ومن لا مركز له', () => {
    expect(rows).toHaveLength(5);
    expect(row('u1')).toMatchObject({ roles: ['center_supervisor', 'teacher'], phone: '00970591', teacherCenters: ['ca'] });
    expect(row('u4').roles).toEqual(['hifz_supervisor', 'teacher']);
    expect(academyRoles(row('u4'))).toEqual(['hifz_supervisor']);
  });
  it('طلاب التحفيظ والدورات عددان منفصلان، والتحفيظ أولاً', () => {
    expect([studentsOf(row('u1'), 'hifz'), studentsOf(row('u1'), 'course')]).toEqual([2, 1]);
    expect(row('u1').studies.map((s) => s.id)).toEqual(['k1', 'k2']);
  });
  it('يحتاج إلى إجراء: المعطّل يُعدّ ولو كان بلا مركز، ومن حلقته محجوبة عن القارئ ليس بلا حلقة', () => {
    const need = (n: string) => rows.filter((r) => matchesNeed(r, n)).map((r) => r.id);
    expect(need('idle')).toEqual(['u2']);
    expect(need('unplaced')).toEqual(['u5']);
    expect(need('disabled')).toEqual(['u5']);
  });
  it('التصفية بالبحث والدور والمركز والصفة والحساب', () => {
    expect(ids({ q: 'احمد' })).toEqual(['u1']);
    expect(ids({ q: 'HIND' })).toEqual(['u3']);
    expect(ids({ role: 'academy' })).toEqual(['u3', 'u4']);
    expect(ids({ center: 'cb', role: 'teacher' })).toEqual(['u1', 'u2']);
    expect(ids({ kind: 'both' })).toEqual(['u1']);
    expect(ids({ status: 'inactive' })).toEqual(['u5']);
    expect(rows.filter((r) => matchesRole(r, 'teacher'))).toHaveLength(3);
  });
  it('المرشحات في الرابط، ورابط idle=1 السابق يعمل، والقيمة الغريبة تُهمل', () => {
    expect(filtersFromParams({ idle: '1', center: 'ca' })).toEqual({ ...NO_FILTERS, need: 'idle', center: 'ca' });
    expect(filtersFromParams({ role: 'x', kind: 'y', status: 'z', need: 'w' })).toEqual(NO_FILTERS);
    const f = { ...NO_FILTERS, q: 'أحمد', role: 'teacher' };
    expect(filtersFromParams(Object.fromEntries(new URLSearchParams(staffHref(f).split('?')[1])))).toEqual(f);
    expect(staffHref(NO_FILTERS)).toBe('/staff');
  });
  it('الترتيب: الفارغ آخراً في الاتجاهين', () => {
    const by = (asc: boolean) => sortStaff(rows, 'center', asc, (r) => r).map((r) => r.id);
    expect(by(true).slice(-2).sort()).toEqual(['u3', 'u5']);
    expect(by(false).slice(-2).sort()).toEqual(['u3', 'u5']);
    expect(sortStaff(rows, 'students', false, (r) => r)[0]!.id).toBe('u1');
  });
  it('حرفا الصورة الرمزية بلا «ال» التعريف', () => {
    expect([initials('أحمد عبد الله السالم'), initials('ليلى حسن'), initials('نور')]).toEqual(['أ س', 'ل ح', 'ن']);
  });
  it('تمييز العدد', () => {
    const t = (n: number) => countAr(n, 'معلم', 'معلمان', 'معلمين', 'معلماً');
    expect([t(1), t(2), t(8), t(53), t(100)]).toEqual(['معلم واحد', 'معلمان', '8 معلمين', '53 معلماً', '100 معلم']);
  });
});
