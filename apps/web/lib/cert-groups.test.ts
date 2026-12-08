import { describe, expect, it } from 'vitest';
import { groupCertificates } from './cert-groups';

const r = (id: string, exam_id: string | null, center = 'م1', related: string | null = 'اختبار') => ({ id, exam_id, center, related });

describe('groupCertificates', () => {
  it('يجمع بمعرّف الاختبار لا بالعنوان', () => {
    const g = groupCertificates([r('1', 'e1'), r('2', 'e2'), r('3', 'e1')]);
    expect(g.map((x) => x.items.map((i) => i.id))).toEqual([['1', '3'], ['2']]);
  });
  it('اختباران بالعنوان والمركز نفسيهما يبقيان مجموعتين', () => {
    expect(groupCertificates([r('1', 'e1'), r('2', 'e2')])).toHaveLength(2);
  });
  it('غير المرتبطة باختبار تُجمَّع بالمركز والعنوان', () => {
    const g = groupCertificates([r('1', null, 'م1', 'دورة'), r('2', null, 'م1', 'دورة'), r('3', null, 'م2', 'دورة')]);
    expect(g.map((x) => x.items.length)).toEqual([2, 1]);
  });
  it('عنوان المجموعة يضم المركز والاختبار', () => {
    expect(groupCertificates([r('1', 'e1', 'النور', 'ختام')])[0]!.title).toBe('النور · ختام');
  });
});
