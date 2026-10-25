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

export const HTTP_STATUS: Record<ErrorCode, number> = {
  unauthenticated: 401,
  mfa_required: 403,
  forbidden: 403,
  not_found: 404,
  validation_failed: 422,
  invalid_state: 409,
  stale_version: 409,
  conflict: 409,
  duplicate: 409,
  in_progress: 409,
  idempotency_key_reused: 422,
  rate_limited: 429,
  app_version_unsupported: 426,
  device_revoked: 403,
  internal: 500,
};

export const MESSAGE_AR: Record<ErrorCode, string> = {
  unauthenticated: 'يلزم تسجيل الدخول',
  mfa_required: 'هذه العملية تتطلب التحقق بخطوتين',
  forbidden: 'لا تملك صلاحية تنفيذ هذه العملية',
  not_found: 'العنصر غير موجود',
  validation_failed: 'البيانات المُدخلة غير صالحة',
  invalid_state: 'الحالة الحالية لا تسمح بهذه العملية',
  stale_version: 'تغيّر العنصر منذ آخر قراءة، أعد التحميل',
  conflict: 'يوجد تعارض مع بيانات أخرى',
  duplicate: 'العملية مكررة',
  in_progress: 'العملية قيد التنفيذ، أعد المحاولة بعد قليل',
  idempotency_key_reused: 'مفتاح التكرار استُخدم مع بيانات مختلفة',
  rate_limited: 'محاولات كثيرة، أعد المحاولة لاحقاً',
  app_version_unsupported: 'إصدار التطبيق قديم، يلزم التحديث',
  device_revoked: 'تم إلغاء هذا الجهاز',
  internal: 'حدث خطأ غير متوقع',
};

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
