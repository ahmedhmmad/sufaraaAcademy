import { describe, expect, it } from 'vitest';
import { defaultProgramOf } from './default-program';

describe('البرنامج الافتراضي للحلقة (spec/99 ب)', () => {
  it('افتراضي الحلقة إن كان من برامجها', () => expect(defaultProgramOf(['hifz', 'arabic_reading'], 'arabic_reading')).toBe('arabic_reading'));
  it('وإلا تحفيظ', () => expect(defaultProgramOf(['tathbeet', 'hifz'], 'gone')).toBe('hifz'));
  it('وإلا أول برامجها', () => expect(defaultProgramOf(['tathbeet'], null)).toBe('tathbeet'));
});
