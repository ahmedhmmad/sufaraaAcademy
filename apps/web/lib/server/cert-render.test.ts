import { describe, expect, it } from 'vitest';
import { certificateHtml, fillBody, kindLine, type RenderData } from './cert-render';

const BODY =
  'تشهد أكاديمية سفراء القرآن بأن {student_word} {student} و{born} في {birth_place} قد {completed} دورة {course} في {center} وقد {passed} اختبار لجنة مختصة ثم {got} على تقدير {grade}.';

const make = (data: RenderData['data']): RenderData => ({
  id: 'x', serial: 'S', verify_code: 'V', student: 'أحمد', center: 'مركز النور', center_code: 'C', created_at: '',
  template: { kind: 'course_completion', title: 'شهادة', body: BODY, background_key: null },
  data, signatures: [],
});
const strip = (s: string) => s.replace(/<\/?b>/g, '');

describe('fillBody (spec/104)', () => {
  it('صيغة المذكر مع مكان الميلاد', () => {
    expect(strip(fillBody(BODY, make({ gender: 'm', birth_place: 'غزة', course: 'التجويد', grade: 'ممتاز' }), new Date()))).toBe(
      'تشهد أكاديمية سفراء القرآن بأن الطالب أحمد والمولود في غزة قد أتمّ دورة التجويد في مركز النور وقد اجتاز اختبار لجنة مختصة ثم حصل على تقدير ممتاز.',
    );
  });
  it('صيغة المؤنث', () => {
    const out = strip(fillBody(BODY, make({ gender: 'f', birth_place: 'غزة', course: 'التجويد', grade: 'جيد جداً' }), new Date()));
    expect(out).toContain('الطالبة أحمد والمولودة في غزة قد أتمّت');
    expect(out).toContain('وقد اجتازت اختبار لجنة مختصة ثم حصلت على تقدير جيد جداً');
  });
  it('يحذف مقطع الميلاد إن غاب مكانه', () => {
    const out = strip(fillBody(BODY, make({ gender: 'm', birth_place: null, course: 'التجويد', grade: 'ممتاز' }), new Date()));
    expect(out).toContain('بأن الطالب أحمد قد أتمّ دورة');
    expect(out).not.toContain('المولود');
  });
  it('القيم بخط عريض وكلمات الجنس بلا تمييز', () => {
    const out = fillBody(BODY, make({ gender: 'm', birth_place: 'غزة', course: 'ت', grade: 'ج' }), new Date());
    expect(out).toContain('<b>أحمد</b>');
    expect(out).not.toContain('<b>الطالب</b>');
  });
});

describe('fillBody {program} (committee exam)', () => {
  const PBODY = 'قد {completed} برنامج {program} في {center} وحصل على {grade}.';
  it('يملأ اسم البرنامج بخط عريض', () => {
    const out = fillBody(PBODY, make({ gender: 'm', program: 'الإتقان', grade: 'ممتاز' }), new Date());
    expect(out).toContain('<b>الإتقان</b>');
    expect(strip(out)).toContain('برنامج الإتقان في مركز النور');
  });
  it('لا يترك المتغير خاماً إن غاب البرنامج', () => {
    const out = strip(fillBody(PBODY, make({ gender: 'm', grade: 'ممتاز' }), new Date()));
    expect(out).not.toContain('{program}');
  });
});

describe('kindLine (D251)', () => {
  it('يُحذف إن كرّره العنوان', () => {
    expect(kindLine('شهادة إتمام دورة', 'course_completion')).toBe('');
    expect(kindLine('شهادة اتمام دورة', 'course_completion')).toBe('');
  });
  it('ويبقى إن لم يذكره العنوان', () => {
    expect(kindLine('شهادة تقدير', 'course_completion')).toContain('إتمام دورة');
  });
});

describe('كتلة التوقيع في الشهادة (2026-12-08)', () => {
  const html = (honorific: string | null) =>
    certificateHtml(
      { ...make({ gender: 'm', birth_place: null, course: 'ت', grade: 'ج' }), signatures: [{ title: 'المعلم', name: 'محمد علي حسن', honorific, signature_key: null, signed_at: null }] },
      new Date(),
      'https://x/verify/T',
    );
  it('«أ.» افتراضياً، ولقب صاحبه إن ضبطه، وبلا عبارة تحت رمز التحقق', async () => {
    const plain = await html(null);
    expect(plain).toContain('أ. محمد علي حسن');
    expect(plain).not.toContain('للتحقق من الشهادة');
    expect(await html('د.')).toContain('د. محمد علي حسن');
  });
});

describe('تخطيط الشهادة (ترويسة بالتاريخين واسم الطالب في شريط)', () => {
  it('يطبع التاريخين الهجري والميلادي واسم الطالب بصنف stu، والتوقيعات في أعمدة', async () => {
    const html = await certificateHtml(
      { ...make({ gender: 'm', birth_place: null, course: 'ت', grade: 'ج' }), signatures: [{ title: 'المحفظ', name: 'محمد علي حسن', signature_key: null, signed_at: null }] },
      new Date('2026-12-09T09:00:00Z'),
      'https://x/verify/T',
    );
    expect(html).toContain('التاريخ الهجري');
    expect(html).toContain('جمادى الآخرة 1448هـ');
    expect(html).toContain('التاريخ الميلادي');
    expect(html).toContain('2026م');
    expect(html).toContain('<div>أحمد</div>');
  });
});

describe('بلد الطالب (D260)', () => {
  it('غزة افتراضياً وتُعدَّل إن ضُبطت', () => {
    const b = 'المولود في {country}';
    expect(strip(fillBody(b, make({ gender: 'm' }), new Date()))).toBe('المولود في غزة');
    expect(strip(fillBody(b, make({ gender: 'm', country: 'الأردن' }), new Date()))).toBe('المولود في الأردن');
  });
});

describe('عنوان الشهادة الطويل', () => {
  it('بسطر واحد وبخط أصغر من القصير', async () => {
    const pt = async (title: string) => {
      const html = await certificateHtml({ ...make({ gender: 'm' }), template: { kind: 'course_completion', title, body: 'x {student}', background_key: null } }, new Date(), 'https://x/v/T');
      return Number(/class="t title"[^>]*><div style="font-size:(\d+)pt/.exec(html)![1]);
    };
    expect(await pt('شهادة اجتياز جزء')).toBe(50);
    expect(await pt('شهادة اجتياز الجزء الثلاثين من القرآن الكريم بتقدير ممتاز')).toBeLessThan(35);
  });
});

describe('عنوان إتمام الدورة المخطوط', () => {
  const html = (title: string) => certificateHtml({ ...make({ gender: 'm' }), template: { kind: 'course_completion', title, body: 'x {student}', background_key: null } }, new Date(), 'https://x/v/T');
  it('«شهادة إتمام دورة …» مدمج بالخط المخطوط في الخلفية فلا يُرسم نصاً ولا سطر فرعي', async () => {
    for (const t of ['شهادة إتمام دورة', 'شهادة إتمام دورة القراءة العربية']) {
      const h = await html(t);
      expect(h).not.toContain('class="t title"');
      expect(h).not.toContain('class="t sub"');
    }
  });
  it('وغيره من العناوين يُرسم نصاً', async () => {
    expect(await html('شهادة اجتياز جزء')).toContain('class="t title"');
  });
});

describe('سطر الترويسة تحت اسم الأكاديمية (D262، D263)', () => {
  const head = (kind: string, title: string, department?: 'hifz' | 'course' | null) =>
    certificateHtml({ ...make({ gender: 'm' }), department, template: { kind, title, body: 'x {student}', background_key: null } }, new Date(), 'https://x/v/T');
  it('القسم من نوع الحلقة إن وُجد، وإلا من نوع القالب', async () => {
    expect(await head('course_completion', 'شهادة إتمام دورة القراءة العربية')).toContain('>قسم الدورات<');
    expect(await head('program_completion', 'شهادة إنهاء برنامج')).toContain('>قسم التحفيظ<');
    // القراءة العربية في حلقة تحفيظ تتبع التحفيظ، وفي حلقة دورة تتبع الدورات
    expect(await head('course_completion', 'شهادة إتمام دورة القراءة العربية', 'hifz')).toContain('>قسم التحفيظ<');
    expect(await head('program_completion', 'شهادة', 'course')).toContain('>قسم الدورات<');
    expect(await head('course_completion', 'شهادة إتمام دورة', 'course')).not.toContain('>مركز النور<');
  });
});

describe('تاريخ الميلاد وصيغة الأنثى وعنوان «شهادة» (D264)', () => {
  const body = 'تشهد بأن {student_word} {student} و{born} بتاريخ {birth_date} في {country} قد {completed} دورة {course}.';
  it('يملأ {birth_date} بتاريخ لاتيني الأرقام، وللأنثى الطالبة والمولودة وأتمّت', () => {
    const out = fillBody(body, make({ gender: 'f', birth_place: 'غزة', birth_date: '2012-05-14', course: 'ت' }), new Date());
    expect(out).toContain('الطالبة');
    expect(out).toContain('المولودة');
    expect(out).toContain('أتمّت');
    expect(out).toMatch(/<b>14[^<]*2012<\/b>/);
  });
  it('بلا تاريخ ميلاد يُحذف «بتاريخ …» وحده', () => {
    const out = fillBody(body, make({ gender: 'm', birth_place: 'غزة', course: 'ت' }), new Date());
    expect(out).not.toContain('بتاريخ');
    expect(out).not.toContain('{birth_date}');
    expect(out).toContain('والمولود في');
  });
  it('عنوان «شهادة» وحده مخطوط في خلفيته فلا يُرسم نصاً', async () => {
    const html = await certificateHtml({ ...make({ gender: 'm' }), template: { kind: 'program_completion', title: 'شهادة', body: 'x {student}', background_key: null } }, new Date(), 'https://x/v/T');
    expect(html).not.toContain('class="t title"');
  });
});
