// تنقية ما يُرسل إلى Sentry: لا أسماء ولا هواتف ولا بريد ولا توكنات ولا كلمات مرور (الخطة 2.5، docs/ops/monitoring.md).
// دوال نقية بلا اعتماد على Sentry، فتُختبر مباشرة. تُستخدم في beforeSend و beforeBreadcrumb.

/** مفاتيح تُحجب قيمها مهما كانت */
const SENSITIVE_KEY =
  /pass(word)?|token|secret|authorization|cookie|api[-_]?key|apikey|bearer|jwt|session|national|phone|mobile|email|username|full_?name|idempotency|birth|address/i;

const JWT_RE = /eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{5,}/g;
const EMAIL_RE = /[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/g;
const PHONE_RE = /\+\d{8,15}/g;

const REDACTED = '[redacted]';
const MAX_DEPTH = 8;

export function scrubString(value: string): string {
  return value.replace(JWT_RE, '[jwt]').replace(EMAIL_RE, '[email]').replace(PHONE_RE, '[phone]');
}

export function scrubValue(value: unknown, depth = 0): unknown {
  if (typeof value === 'string') return scrubString(value);
  if (value === null || typeof value !== 'object') return value;
  if (depth >= MAX_DEPTH) return '[truncated]';
  if (Array.isArray(value)) return value.map((v) => scrubValue(v, depth + 1));
  const out: Record<string, unknown> = {};
  for (const [key, v] of Object.entries(value as Record<string, unknown>)) {
    out[key] = SENSITIVE_KEY.test(key) ? REDACTED : scrubValue(v, depth + 1);
  }
  return out;
}

/** يُرجع نسخة منقّاة ولا يعدّل الأصل. */
export function scrubEvent<T>(event: T): T {
  if (event === null || typeof event !== 'object') return event;
  const e = scrubValue(event) as Record<string, any>;

  // المستخدم: المعرف فقط (UUID لا يكشف هوية خارج النظام)
  const original = event as Record<string, any>;
  if (original.user && typeof original.user === 'object') {
    e.user = typeof original.user.id === 'string' ? { id: original.user.id } : undefined;
  }
  // الطلب: لا جسم ولا كوكيز ولا استعلام ولا عنوان IP
  if (e.request && typeof e.request === 'object') {
    delete e.request.cookies;
    delete e.request.data;
    delete e.request.query_string;
    if (e.request.env) delete e.request.env;
  }
  delete e.server_name;
  return e as T;
}
