import { describe, expect, it } from 'vitest';
import { GET } from './route';

describe('رابط التنزيل القديم (D309)', () => {
  it('يحوّل إلى صفحة التطبيق في Google Play', () => {
    const res = GET();
    expect(res.status).toBe(302);
    expect(res.headers.get('location')).toBe('https://play.google.com/store/apps/details?id=com.sufaraaalquran.app');
  });
});
