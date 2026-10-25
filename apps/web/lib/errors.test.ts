import { describe, expect, it } from 'vitest';
import { AppError, mapPgError } from './errors';

describe('mapPgError', () => {
  it('يحوّل أخطاءنا (P0001) إلى رمزها مع التفاصيل', () => {
    const e = mapPgError({ code: 'P0001', message: 'forbidden', details: '{"reason":"forbidden:users.create_staff"}' });
    expect(e.code).toBe('forbidden');
    expect(e.status).toBe(403);
    expect(e.details).toEqual({ reason: 'forbidden:users.create_staff' });
  });

  it('يتحمل تفاصيل غير JSON', () => {
    expect(mapPgError({ code: 'P0001', message: 'in_progress', details: 'not json' }).details).toEqual({});
  });

  it('permission denied يصبح forbidden', () => {
    expect(mapPgError({ code: '42501', message: 'permission denied for table x' }).code).toBe('forbidden');
  });

  it('رسالة P0001 مجهولة أو خطأ قاعدة آخر يصبح internal دون تسريب نصه', () => {
    const e = mapPgError({ code: 'P0001', message: 'some internal text' });
    expect(e.code).toBe('internal');
    expect(JSON.stringify(e.toJSON())).not.toContain('some internal text');
    expect(mapPgError({ code: '22023', message: 'cannot get array length' }).code).toBe('internal');
  });
});

describe('AppError', () => {
  it('يسلسل بصيغة الأخطاء الموحدة بالعربية', () => {
    const j = new AppError('validation_failed', { fields: ['a'] }).toJSON();
    expect(j.code).toBe('validation_failed');
    expect(j.message_ar).toMatch(/غير صالحة/);
    expect(j.details).toEqual({ fields: ['a'] });
  });
});
