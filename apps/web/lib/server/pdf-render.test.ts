import { describe, expect, it } from 'vitest';
import { REASON_AR } from '@/lib/errors';
import { printBlock } from './pdf-render';

describe('سبب منع ملف PDF', () => {
  const want = '/report-print/monthly/1';
  it('الصفحة المطلوبة فُتحت', () => expect(printBlock(200, want, want)).toBeNull());
  it('معلم لم يحدّث بياناته: السبب صريح وله رسالة', () => {
    expect(printBlock(200, '/complete-profile', want)).toEqual({ status: 403, reason: 'teacher_profile_pending' });
    expect(REASON_AR.teacher_profile_pending).toContain('حدّث بياناتك');
  });
  it('جلسة منتهية أو صلاحية ناقصة: منع بلا سبب خاص', () => {
    expect(printBlock(200, '/login', want)).toEqual({ status: 403 });
    expect(printBlock(403, want, want)).toEqual({ status: 403 });
  });
  it('تقرير غير موجود', () => expect(printBlock(404, want, want)).toEqual({ status: 404 }));
});
