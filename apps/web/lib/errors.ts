// صيغة الأخطاء الموحدة (docs/spec/01-architecture.md §5)

export type ErrorCode =
  | 'unauthenticated'
  | 'mfa_required'
  | 'forbidden'
  | 'not_found'
  | 'validation_failed'
  | 'invalid_state'
  | 'stale_version'
  | 'conflict'
  | 'duplicate'
  | 'in_progress'
  | 'idempotency_key_reused'
  | 'rate_limited'
  | 'app_version_unsupported'
  | 'device_revoked'
  | 'internal';

import dictionary from './error-dictionary.json';

// الرموز والحالات والرسائل من القاموس المشترك (M6): لا تُكرَّر هنا
export const HTTP_STATUS = Object.fromEntries(Object.entries(dictionary.codes).map(([k, v]) => [k, v.status])) as Record<ErrorCode, number>;
export const MESSAGE_AR = Object.fromEntries(Object.entries(dictionary.codes).map(([k, v]) => [k, v.message])) as Record<ErrorCode, string>;
export const REASON_AR: Record<string, string> = dictionary.reasons;
export const PERMISSION_AR: Record<string, string> = dictionary.permissions;

export class AppError extends Error {
  readonly code: ErrorCode;
  readonly details: Record<string, unknown>;

  constructor(code: ErrorCode, details: Record<string, unknown> = {}) {
    super(code);
    this.name = 'AppError';
    this.code = code;
    this.details = details;
  }

  get status(): number {
    return HTTP_STATUS[this.code];
  }

  toJSON() {
    return { code: this.code, message_ar: MESSAGE_AR[this.code], details: this.details };
  }
}

const KNOWN = new Set<string>(Object.keys(HTTP_STATUS));

interface PgLikeError {
  code?: string | null;
  message?: string | null;
  details?: string | null;
}

/** يحوّل خطأ PostgREST/RPC إلى AppError. أخطاؤنا ترفع P0001 ورسالتها رمز الخطأ. */
export function mapPgError(error: PgLikeError): AppError {
  const message = error.message ?? '';
  if (error.code === 'P0001' && KNOWN.has(message)) {
    let details: Record<string, unknown> = {};
    if (error.details) {
      try {
        const parsed: unknown = JSON.parse(error.details);
        if (parsed && typeof parsed === 'object') details = parsed as Record<string, unknown>;
      } catch {
        /* تفاصيل غير JSON: تُهمل */
      }
    }
    return new AppError(message as ErrorCode, details);
  }
  if (error.code === '42501') return new AppError('forbidden');
  // لا نكشف رسائل القاعدة الداخلية للعميل
  return new AppError('internal');
}
