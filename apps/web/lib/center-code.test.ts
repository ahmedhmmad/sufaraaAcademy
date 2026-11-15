import { describe, expect, it } from 'vitest';
import { centerCodeBase } from './center-code';

describe('centerCodeBase: أساس رمز المركز من اسمه', () => {
  it.each([
    ['العاشر من رمضان', 'ASHR-RMDN'],
    ['مركز العاشر من رمضان', 'ASHR-RMDN'],
    ['مركز الركيزة', 'RKYZ'],
    ['القاهرة الجديدة', 'QHR-JDYD'],
    ['مركز Cairo 2', 'CAIR-2'],
    ['مركز ١٢', '12'],
  ])('%s', (name, base) => expect(centerCodeBase(name)).toBe(base));

  it('كلمة واحدة، وأسماء بلا كلمات مميزة تعطي فراغاً (فيستعمل الخادم CENTER)', () => {
    expect(centerCodeBase('مركز')).toBe('');
    expect(centerCodeBase('')).toBe('');
  });

  it('لا ينتج أكثر من كلمتين ولا حرفاً غير مسموح', () => {
    const base = centerCodeBase('مركز النور الساطع المضيء الجميل');
    expect(base).toMatch(/^[A-Z0-9]+(-[A-Z0-9]+)?$/);
    expect(base.length).toBeLessThanOrEqual(9);
  });
});
