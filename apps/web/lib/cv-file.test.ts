import { describe, expect, it } from 'vitest';
import { cvContentMatches, cvProblem, MAX_CV_BYTES } from './cv-file';

describe('السيرة الذاتية (D277)', () => {
  it('النوع والحجم برسالة تذكر السبب', () => {
    expect(cvProblem('cv.PDF', 10)).toBeNull();
    expect(cvProblem('cv.exe', 10)).toContain('PDF أو Word');
    expect(cvProblem('cv', 10)).toContain('نوع الملف');
    expect(cvProblem('cv.pdf', 0)).toContain('فارغ');
    expect(cvProblem('cv.pdf', MAX_CV_BYTES + 1024 * 1024)).toContain('6.0 ميجابايت');
  });
  it('المحتوى يطابق الامتداد', () => {
    expect(cvContentMatches(new TextEncoder().encode('%PDF-1.7'), 'pdf')).toBe(true);
    expect(cvContentMatches(new TextEncoder().encode('<html>'), 'pdf')).toBe(false);
    expect(cvContentMatches(new Uint8Array([0x50, 0x4b, 3, 4]), 'docx')).toBe(true);
  });
});
