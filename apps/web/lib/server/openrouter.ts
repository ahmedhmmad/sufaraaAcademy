// الاتصال بـ OpenRouter (D225). لا يُرسل إلا ما يمرره المستدعي؛ و«اختبار الاتصال» يرسل كلمة واحدة بلا أي بيانات من النظام.
const ENDPOINT = 'https://openrouter.ai/api/v1/chat/completions';

export type TestResult = { ok: true; model: string; ms: number } | { ok: false; message: string };

/** رسالة عربية لرمز HTTP من OpenRouter */
export function openRouterError(status: number, detail = ''): string {
  if (status === 401) return 'المفتاح غير صحيح أو أُلغي: أنشئ مفتاحاً جديداً من حسابك في OpenRouter';
  if (status === 402) return 'رصيد حساب OpenRouter لا يكفي: أضف رصيداً ثم أعد الاختبار';
  if (status === 403) return 'رفض OpenRouter الطلب لهذا المفتاح أو النموذج';
  if (status === 404 || (status === 400 && /model/i.test(detail))) return 'النموذج غير موجود في OpenRouter: تحقق من اسمه (مثل meta-llama/llama-3.3-70b-instruct:free)';
  if (status === 408 || status === 504) return 'انتهت مهلة الرد من OpenRouter: أعد المحاولة';
  if (status === 429) return 'تجاوزت حد الطلبات في OpenRouter: أعد المحاولة بعد قليل';
  return `تعذّر الاتصال بـ OpenRouter (${status})`;
}

export async function testOpenRouter(apiKey: string, model: string, fetcher: typeof fetch = fetch): Promise<TestResult> {
  const t0 = Date.now();
  let res: Response;
  try {
    res = await fetcher(ENDPOINT, {
      method: 'POST',
      headers: { authorization: `Bearer ${apiKey}`, 'content-type': 'application/json' },
      body: JSON.stringify({ model, messages: [{ role: 'user', content: 'Reply with: ok' }], max_tokens: 5 }),
      signal: AbortSignal.timeout(20_000),
    });
  } catch {
    return { ok: false, message: 'تعذّر الوصول إلى OpenRouter من الخادم: تحقق من اتصال الخادم بالإنترنت' };
  }
  const json = (await res.json().catch(() => ({}))) as { model?: unknown; error?: { message?: unknown } };
  if (!res.ok) return { ok: false, message: openRouterError(res.status, typeof json.error?.message === 'string' ? json.error.message : '') };
  return { ok: true, model: typeof json.model === 'string' ? json.model : model, ms: Date.now() - t0 };
}
