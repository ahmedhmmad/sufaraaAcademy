import { describe, expect, it } from 'vitest';
import { scrubEvent, scrubString, scrubValue } from './sentry-scrub';

const JWT = 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.dBjftJeZ4CVPmB92K27uhbUJU1p1r';

describe('scrubString', () => {
  it('يحجب JWT والبريد والجوال داخل النصوص', () => {
    const s = scrubString(`فشل لـ ahmad@example.org برقم +201012345678 بتوكن ${JWT}`);
    expect(s).toBe('فشل لـ [email] برقم [phone] بتوكن [jwt]');
  });
  it('لا يمس النص العادي', () => expect(scrubString('forbidden: users.create_staff')).toBe('forbidden: users.create_staff'));
});

describe('scrubValue', () => {
  it('يحجب المفاتيح الحساسة بأسمائها المختلفة', () => {
    const out = scrubValue({
      password: 'x',
      new_password: 'y',
      Authorization: `Bearer ${JWT}`,
      access_token: 't',
      apikey: 'k',
      national_id: '123',
      phone: '+20100000000',
      email: 'a@b.org',
      username: 'ahmad.k23',
      full_name: 'أحمد علي',
      'idempotency-key': 'abc',
      status: 403,
      code: 'forbidden',
    }) as Record<string, unknown>;
    for (const k of ['password', 'new_password', 'Authorization', 'access_token', 'apikey', 'national_id', 'phone', 'email', 'username', 'full_name', 'idempotency-key']) {
      expect(out[k]).toBe('[redacted]');
    }
    expect(out.status).toBe(403);
    expect(out.code).toBe('forbidden');
  });

  it('يدخل في المصفوفات والكائنات المتداخلة', () => {
    const out = scrubValue({ a: [{ token: 't', ok: 1 }], b: { c: { secret: 's', note: 'مراسلة a@b.org' } } }) as any;
    expect(out.a[0]).toEqual({ token: '[redacted]', ok: 1 });
    expect(out.b.c.secret).toBe('[redacted]');
    expect(out.b.c.note).toBe('مراسلة [email]');
  });

  it('يقطع العمق الزائد ولا يدخل في حلقة', () => {
    const deep: any = {};
    let cur = deep;
    for (let i = 0; i < 20; i++) cur = cur.next = {};
    expect(JSON.stringify(scrubValue(deep))).toContain('[truncated]');
  });
});

describe('scrubEvent', () => {
  const event = {
    message: 'فشل دخول ui.admin@example.org',
    server_name: 'host-1',
    user: { id: '2f4c-uuid', email: 'a@b.org', username: 'ahmad', ip_address: '1.2.3.4' },
    request: {
      url: 'http://localhost/api/v1/users',
      method: 'POST',
      headers: { authorization: `Bearer ${JWT}`, 'idempotency-key': 'k', 'user-agent': 'x' },
      cookies: { sb: 'session' },
      data: { password: 'p', kind: 'student' },
      query_string: 'token=abc',
    },
    exception: { values: [{ type: 'Error', value: `bad token ${JWT}` }] },
    extra: { password: 'p' },
  };

  it('يزيل بيانات الطلب والمستخدم ويبقي المعرف والأخطاء', () => {
    const out = scrubEvent(event) as any;
    expect(out.user).toEqual({ id: '2f4c-uuid' });
    expect(out.request.cookies).toBeUndefined();
    expect(out.request.data).toBeUndefined();
    expect(out.request.query_string).toBeUndefined();
    expect(out.request.headers.authorization).toBe('[redacted]');
    expect(out.request.headers['idempotency-key']).toBe('[redacted]');
    expect(out.request.headers['user-agent']).toBe('x');
    expect(out.request.method).toBe('POST');
    expect(out.server_name).toBeUndefined();
    expect(out.message).toBe('فشل دخول [email]');
    expect(out.exception.values[0].value).toBe('bad token [jwt]');
    expect(out.extra.password).toBe('[redacted]');
  });

  it('لا يعدّل الحدث الأصلي', () => {
    const copy = JSON.parse(JSON.stringify(event));
    scrubEvent(event);
    expect(event).toEqual(copy);
  });

  it('لا يسرّب أي قيمة حساسة في الناتج النهائي', () => {
    const text = JSON.stringify(scrubEvent(event));
    for (const leak of ['a@b.org', 'ahmad', '1.2.3.4', 'session', 'token=abc', JWT, 'ui.admin']) {
      expect(text).not.toContain(leak);
    }
  });

  it('يتحمل القيم غير الكائنية', () => {
    expect(scrubEvent(null)).toBeNull();
    expect(scrubEvent('نص' as unknown)).toBe('نص');
  });
});
