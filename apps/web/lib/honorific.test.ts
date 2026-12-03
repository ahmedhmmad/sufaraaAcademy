import { describe, expect, it } from 'vitest';
import { signerDisplay, threePartName } from './honorific';

describe('الاسم الثلاثي في التوقيع', () => {
  it('الاسم والأب والعائلة', () => {
    expect(threePartName('أحمد محمد عبد الله أبو زعنونة')).toBe('أحمد محمد أبو زعنونة');
    expect(threePartName('إبراهيم خليل محمود الحتو')).toBe('إبراهيم خليل الحتو');
  });
  it('الأجزاء المركّبة جزء واحد', () => {
    expect(threePartName('عبد الله محمد نور الدين الغول')).toBe('عبد الله محمد الغول');
    expect(threePartName('هنادي أبو عيسى')).toBe('هنادي أبو عيسى');
  });
  it('الثلاثي وما دونه كما هو', () => {
    expect(threePartName('  أحمد   محمد  ')).toBe('أحمد محمد');
    expect(threePartName('أحمد محمد الحتو')).toBe('أحمد محمد الحتو');
  });
  it('مع اللقب', () => {
    expect(signerDisplay('أحمد محمد عبد الله أبو زعنونة', 'د.')).toBe('د. أحمد محمد أبو زعنونة');
  });
});

describe('الاسم المختصر', () => {
  it('الأول والأخير', async () => {
    const { shortName } = await import('./honorific');
    expect(shortName('عبدالرحمن محمود وصفي أبو زعنونة')).toBe('عبدالرحمن أبو زعنونة');
    expect(shortName('عبد الرحمن محمود الحتو')).toBe('عبد الرحمن الحتو');
    expect(shortName('أمل جبر عبد اشتيوي')).toBe('أمل اشتيوي');
    expect(shortName('محمد عبد ربه أحمد')).toBe('محمد أحمد');
    expect(shortName('مدير فحص')).toBe('مدير فحص');
  });
});
