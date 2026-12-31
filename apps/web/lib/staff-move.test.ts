import { describe, expect, it } from 'vitest';
import { circlesArg, defaultRestore, NO_TEACHER, undecided, type LeavingCircle, type ReturningCircle, type StaffMovePreview } from './staff-move';

const leaving = (id: string, needs_choice: boolean): LeavingCircle => ({ id, name: id, group_note: null, type: 'hifz', kind: 'main', students: needs_choice ? 3 : 0, vacates: true, needs_choice, can_assign: true, can_move: true });
const returning = (id: string, main_teacher: string | null): ReturningCircle => ({ id, name: id, group_note: null, type: 'hifz', students: 2, ended_on: '2026-11-16', main_teacher, can_restore: !main_teacher });
const p: StaffMovePreview = { leaving: [leaving('a', true), leaving('b', true), leaving('empty', false)], teachers: [{ id: 't', name: 'بديل' }], returning: [returning('x', null), returning('y', 'معلم آخر')] };

describe('حلقات المعلم عند النقل والعودة (D303)', () => {
  it('كل حلقة فيها طلاب تحتاج اختياراً، و«بلا معلم» اختيار', () => {
    expect(undecided(p, {}).map((c) => c.id)).toEqual(['a', 'b']);
    expect(undecided(p, { a: 't' }).map((c) => c.id)).toEqual(['b']);
    expect(undecided(p, { a: 't', b: NO_TEACHER })).toEqual([]);
  });
  it('يُرسل ما اختير وحده، و«بلا معلم» null', () => {
    expect(circlesArg(p, { a: 't', b: NO_TEACHER, empty: '', gone: 't' })).toEqual([{ circle_id: 'a', teacher_id: 't' }, { circle_id: 'b', teacher_id: null }]);
  });
  it('المحدد مسبقاً للاسترجاع ما ليس له معلم رئيسي', () => {
    expect(defaultRestore(p)).toEqual(['x']);
  });
});
