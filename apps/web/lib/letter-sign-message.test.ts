import { describe, expect, it } from 'vitest';
import { fillName, letterSignMessageTemplate } from './letter-message';

describe('رسالة الحث على التوقيع (D214)', () => {
  it('فيها الاسم والعنوان ورابط المسودات مصفّاة بالعنوان', () => {
    const t = fillName(letterSignMessageTemplate({ kind: 'circular', title: 'تعميم الدوام', subject: null }, 'https://x.test/'), 'أ. أحمد');
    expect(t).toContain('أ. أحمد');
    expect(t).toContain('«تعميم الدوام»');
    expect(t).toContain(`https://x.test/correspondence/circulars?tab=drafts&q=${encodeURIComponent('تعميم الدوام')}`);
  });
  it('المحضر إلى صفحة المحاضر', () => {
    expect(letterSignMessageTemplate({ kind: 'minutes', title: 'م', subject: 'س' }, 'https://x.test')).toContain('/correspondence/minutes?tab=drafts');
  });
});
