import { describe, expect, it } from 'vitest';
import { approvalMessage, defaultCommittee, filterStaff, parseExternal, type CommitteeStaff } from './course-committee';

const staff: CommitteeStaff[] = [
  { user_id: 'a', name: 'سارة الحلو', centers: 'أم الدرداء', group: 1 },
  { user_id: 'b', name: 'هنادي', centers: 'أم الدرداء', group: 2 },
  { user_id: 'c', name: 'هديل', centers: 'فاطمة الزهراء', group: 3 },
];

describe('لجنة اختبار الدورة (D280)', () => {
  it('الأسماء الخارجية: سطر لكل اسم بلا فراغ ولا تكرار', () => {
    expect(parseExternal(' د.  أحمد \r\n\nد. أحمد\nمنى')).toEqual(['د. أحمد', 'منى']);
    expect(parseExternal('  \n')).toEqual([]);
  });
  it('البحث بالاسم والمركز يُبقي المختارين', () => {
    expect(filterStaff(staff, 'فاطمة', ['a']).map((s) => s.user_id)).toEqual(['a', 'c']);
    expect(filterStaff(staff, ' ', [])).toHaveLength(3);
  });
  it('المبدئي معلم الدورة', () => {
    expect(defaultCommittee(staff)).toEqual(['a']);
    expect(defaultCommittee(staff, 'c')).toEqual(['a']);
    expect(defaultCommittee([...staff, { user_id: 'd', name: 'م', centers: null, group: 1 }], 'd')).toEqual(['d']);
  });
  it('رسالة الاعتماد تذكر ما طُلب وما تعذّر', () => {
    expect(approvalMessage()).toBe('اعتُمدت النتائج');
    expect(approvalMessage({ requested: 15, skipped: 0 })).toContain('15');
    expect(approvalMessage({ requested: 14, skipped: 1 })).toContain('تعذّر طلب 1');
  });
});
