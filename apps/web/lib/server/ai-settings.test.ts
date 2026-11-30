import { randomBytes } from 'node:crypto';
import { describe, expect, it } from 'vitest';
import { decryptAiKey, encryptAiKey, normalizeApiKey } from './ai-settings';
import { decryptPii } from './pii';
import { openRouterError, testOpenRouter } from './openrouter';

const RAW = randomBytes(32).toString('base64');
// مفتاح وهمي يُبنى وقت التشغيل، فلا يشبه مفتاحاً حقيقياً لماسح الأسرار (gitleaks)
const KEY = ['sk', 'or', 'v1', 'test'.repeat(9)].join('-');

describe('مفتاح OpenRouter المشفَّر (D225)', () => {
  it('يُشفَّر ويُفك، وآخر 4 أحرف للعرض', () => {
    const { token, last4 } = encryptAiKey(KEY, RAW);
    expect(token.startsWith('v1:')).toBe(true);
    expect(token).not.toContain(KEY);
    expect(last4).toBe('test');
    expect(decryptAiKey(token, RAW)).toBe(KEY);
  });

  it('المفتاح الفرعي غير مفتاح الهوية: لا يُفك المشفَّر بمفتاح الهوية مباشرة', () => {
    const { token } = encryptAiKey(KEY, RAW);
    expect(() => decryptPii(token, RAW)).toThrow();
  });

  it('مفتاح تشفير آخر لا يفك', () => {
    const { token } = encryptAiKey(KEY, RAW);
    expect(() => decryptAiKey(token, randomBytes(32).toString('base64'))).toThrow();
  });

  it('التطبيع: يزيل المسافات وعلامات الاتجاه، ويرفض القصير وغير ASCII', () => {
    expect(normalizeApiKey(`  ${KEY}‏\n`)).toBe(KEY);
    expect(normalizeApiKey('sk-or-short')).toBeNull();
    expect(normalizeApiKey('مفتاح-عربي-طويل-جداً-للتجربة-هنا')).toBeNull();
  });
});

describe('اختبار الاتصال بـ OpenRouter', () => {
  it('يرسل كلمة واحدة بالمفتاح والنموذج، بلا بيانات أخرى', async () => {
    let seen: { url: string; init: RequestInit } | null = null;
    const fake = (async (url: string, init: RequestInit) => {
      seen = { url, init };
      return new Response(JSON.stringify({ model: 'meta-llama/llama-3.3-70b-instruct:free', choices: [] }), { status: 200 });
    }) as unknown as typeof fetch;
    const r = await testOpenRouter(KEY, 'meta-llama/llama-3.3-70b-instruct:free', fake);
    expect(r.ok).toBe(true);
    expect(seen!.url).toBe('https://openrouter.ai/api/v1/chat/completions');
    expect((seen!.init.headers as Record<string, string>).authorization).toBe(`Bearer ${KEY}`);
    const body = JSON.parse(String(seen!.init.body)) as { model: string; messages: { content: string }[]; max_tokens: number };
    expect(body).toEqual({ model: 'meta-llama/llama-3.3-70b-instruct:free', messages: [{ role: 'user', content: 'Reply with: ok' }], max_tokens: 5 });
  });

  it('رسائل عربية لأخطاء OpenRouter', async () => {
    const fake = (async () => new Response(JSON.stringify({ error: { message: 'No auth' } }), { status: 401 })) as unknown as typeof fetch;
    const r = await testOpenRouter(KEY, 'x/y', fake);
    expect(r).toEqual({ ok: false, message: openRouterError(401) });
    expect(openRouterError(402)).toContain('رصيد');
    expect(openRouterError(400, 'x is not a valid model ID')).toContain('النموذج');
  });

  it('تعذّر الوصول للشبكة: رسالة واضحة لا استثناء', async () => {
    const fake = (async () => {
      throw new Error('ENOTFOUND');
    }) as unknown as typeof fetch;
    const r = await testOpenRouter(KEY, 'x/y', fake);
    expect(r.ok).toBe(false);
  });
});
