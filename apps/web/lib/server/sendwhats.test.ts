import { afterEach, describe, expect, it, vi } from 'vitest';
import { fillName, letterMessageTemplate } from '../letter-message';
import { getBatch, sendBatch, sendWhatsConfig } from './sendwhats';

const cfg = { url: 'http://sw.test', key: 'k-123' };
const msg = [{ externalId: 'u1', phone: '+970591234561', text: 'نص' }];

afterEach(() => {
  vi.unstubAllGlobals();
  vi.unstubAllEnvs();
});

describe('SendWhats (D133)', () => {
  it('بلا مفتاح: الإرسال الآلي غير مفعّل', () => {
    vi.stubEnv('SENDWHATS_API_KEY', '');
    expect(sendWhatsConfig()).toBeNull();
    vi.stubEnv('SENDWHATS_API_KEY', 'abc');
    expect(sendWhatsConfig()).toEqual({ url: 'http://127.0.0.1:4100', key: 'abc' });
  });

  it('يرسل الدفعة بالمفتاح في الترويسة ويقرأ المقبول والمرفوض', async () => {
    const f = vi.fn(async () => new Response(JSON.stringify({ queued: 1, alreadyKnown: 0, rejected: [{ externalId: 'u2', reason: 'bad' }] }), { status: 202 }));
    vi.stubGlobal('fetch', f);
    const r = await sendBatch(cfg, 'b-1', msg);
    expect(r).toEqual({ ok: true, queued: 1, alreadyKnown: 0, rejected: [{ externalId: 'u2', reason: 'bad' }] });
    const [url, init] = f.mock.calls[0] as unknown as [string, RequestInit];
    expect(url).toBe('http://sw.test/api/v1/external/messages');
    expect((init.headers as Record<string, string>)['x-api-key']).toBe('k-123');
    expect(JSON.parse(init.body as string)).toEqual({ batchId: 'b-1', messages: msg });
  });

  it('رقم الأكاديمية غير متصل: فشل بسببه', async () => {
    vi.stubGlobal('fetch', vi.fn(async () => new Response(JSON.stringify({ message: 'WhatsApp number is disconnected' }), { status: 409 })));
    expect(await sendBatch(cfg, 'b-1', msg)).toEqual({ ok: false, error: 'رقم واتساب الأكاديمية غير متصل في SendWhats (يُعاد ربطه بمسح QR)' });
  });

  it('لا رقم صالح في الدفعة: الكل مرفوض لا فشل الخدمة', async () => {
    vi.stubGlobal('fetch', vi.fn(async () => new Response(JSON.stringify({ message: 'No message in this batch has a valid phone number' }), { status: 400 })));
    const r = await sendBatch(cfg, 'b-1', msg);
    expect(r.ok && r.rejected.map((x) => x.externalId)).toEqual(['u1']);
  });

  it('الخدمة لا تستجيب: فشل لا استثناء', async () => {
    vi.stubGlobal('fetch', vi.fn(async () => { throw new Error('ECONNREFUSED'); }));
    expect(await sendBatch(cfg, 'b-1', msg)).toEqual({ ok: false, error: 'تعذّر الاتصال بخدمة الواتساب' });
    expect(await getBatch(cfg, 'b-1')).toBeNull();
  });

  it('حالة الدفعة', async () => {
    const messages = [{ externalId: 'u1', status: 'delivered', sentAt: null, deliveredAt: '2026-11-19T10:00:00Z', error: null }];
    vi.stubGlobal('fetch', vi.fn(async () => new Response(JSON.stringify({ batchId: 'b 1', messages }), { status: 200 })));
    expect(await getBatch(cfg, 'b 1')).toEqual(messages);
  });

  it('نص الرسالة: النوع والرقم والعنوان ورابط صفحة الاطلاع واسم المستلم', () => {
    const t = letterMessageTemplate({ id: 'abc', kind: 'minutes', title: 'اجتماع المعلمين', subject: null, ref_number: '2026-م001' }, 'https://x.test/');
    const m = fillName(t, 'الشيخ أحمد');
    expect(m).toContain('السلام عليكم ورحمة الله الشيخ أحمد،');
    expect(m).toContain('صدر محضر اجتماع رقم 2026-م001 بعنوان «اجتماع المعلمين».');
    expect(m.endsWith('https://x.test/correspondence/read/abc')).toBe(true);
  });
});
