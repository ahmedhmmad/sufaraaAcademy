// D266 (spec/111): ورقة «تنبيه» و«لفت نظر»: الموظف المعني وتحته «بواسطة مدير مركزه»، وخانة توقيعه مع الموقّعين
import { describe, expect, it } from 'vitest';
import { viaLine } from './letters';
import { letterHtml, type LetterRenderData } from './server/letter-render';

const base: LetterRenderData = {
  id: 'x', kind: 'warning', title: 'تنبيه', subject: null, addressee: null, greeting: null, body: [{ t: 'p', x: 'نص' }], closing: null, issuer_line: null,
  ref_number: '2026-ع001', issued_on: '2026-12-10', verify_code: 'A'.repeat(26),
  signers: [{ name: 'المدير', title: 'مدير الأكاديمية', signed_at: null, signature_key: null }],
  meta: { target_user_id: 'u', target_name: 'محمد أحمد', center_id: 'c', via_center_name: 'النور' },
};
const html = (d: Partial<LetterRenderData>) => letterHtml({ ...base, ...d }, 'https://x.test', null);

describe('تنبيه ولفت نظر', () => {
  it('سطر «بواسطة» لا يكرر كلمة مركز', () => {
    expect(viaLine('النور')).toBe('بواسطة مدير مركز النور');
    expect(viaLine('مركز النور')).toBe('بواسطة مدير مركز النور');
  });

  it('اسم الموظف ثم «بواسطة مدير مركزه» تحته', async () => {
    const h = await html({});
    expect(h).toContain('<p class="to">الأخ/ محمد أحمد</p>');
    expect(h.indexOf('بواسطة مدير مركز النور')).toBeGreaterThan(h.indexOf('الأخ/ محمد أحمد'));
  });

  it('المخاطَب المكتوب في المحرّر يحل محل الاسم التلقائي', async () => {
    const h = await html({ addressee: 'الأخت الفاضلة/ مريم' });
    expect(h).toContain('الأخت الفاضلة/ مريم');
    expect(h).not.toContain('الأخ/ محمد أحمد');
  });

  it('خانة توقيعه أول خانة (أقصى اليمين) قبل الموقّعين بالشكل نفسه', async () => {
    const h = await html({ kind: 'attention' });
    const cell = '<td><div class="t">للعلم والاستلام</div><div class="n">محمد أحمد</div><div class="gap"></div></td>';
    expect(h.indexOf(cell)).toBeGreaterThan(-1);
    expect(h.indexOf(cell)).toBeLessThan(h.indexOf('مدير الأكاديمية'));
  });

  it('بلا مركز: لا سطر «بواسطة»', async () => {
    const h = await html({ meta: { target_user_id: 'u', target_name: 'محمد أحمد', center_id: null, via_center_name: null } });
    expect(h).not.toContain('بواسطة');
  });

  it('الكتاب العادي كما هو', async () => {
    const h = await html({ kind: 'letter' });
    expect(h).not.toContain('للعلم والاستلام');
    expect(h).not.toContain('بواسطة');
  });
});
