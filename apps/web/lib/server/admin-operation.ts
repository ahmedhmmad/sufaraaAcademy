// منسّق عمليات Admin API (الخطة 3.4): authorize ← claim ← execute ← complete.
// لا يعرف شيئاً عن Supabase مباشرة: يستقبل الاعتماديات (deps) لتُختبر دون قاعدة بيانات.
import { AppError, type ErrorCode } from '@/lib/errors';

export type Json = Record<string, unknown>;

export interface AuthorizeResult {
  status: 'authorized' | 'succeeded';
  intent_id: string;
  attempt?: number;
  result?: Json;
}

export interface ClaimResult {
  claimed: boolean;
  reason?: string;
  detail?: string;
}

export interface AdminDeps {
  /** يتحقق من التوكن عند Supabase Auth ويرجع هوية الفاعل، أو null */
  getUser(token: string): Promise<{ id: string } | null>;
  /** RPC التفويض بتوكن المستخدم نفسه. يرمي AppError عند الرفض. */
  authorize(token: string, args: AuthorizeArgs): Promise<AuthorizeResult>;
  /** الحجز الذري بـ service_role */
  claim(intentId: string, actorId: string, payload: Json): Promise<ClaimResult>;
  /** ختم النية بالنجاح (عمليات غير إنشاء الحساب) */
  finish(intentId: string, result: Json): Promise<void>;
  /** ختم النية بالفشل */
  fail(intentId: string, error: Json): Promise<void>;
}

export interface AuthorizeArgs {
  operation: string;
  centerId: string | null;
  payload: Json;
  idempotencyKey: string;
}

export interface OperationContext {
  intentId: string;
  actorId: string;
  centerId: string | null;
  payload: Json;
  idempotencyKey: string;
  finish(result: Json): Promise<void>;
}

export interface OperationOutcome {
  /** ما يُعاد للعميل (قد يحوي كلمة مرور مؤقتة تُعرض مرة واحدة) */
  response: Json;
}

export interface OperationRequest {
  token: string;
  operation: string;
  centerId: string | null;
  payload: Json;
  idempotencyKey: string;
}

export interface OperationResponse {
  replay: boolean;
  data: Json;
}

const CLAIM_REASON_TO_CODE: Record<string, ErrorCode> = {
  forbidden: 'forbidden',
  expired: 'invalid_state',
  mismatch: 'invalid_state',
  already_executing: 'in_progress',
  already_succeeded: 'duplicate',
  already_failed: 'invalid_state',
  already_expired: 'invalid_state',
};

export async function runAdminOperation(
  deps: AdminDeps,
  req: OperationRequest,
  execute: (ctx: OperationContext) => Promise<OperationOutcome>,
): Promise<OperationResponse> {
  // 1) الهوية: من خادم Auth، لا من فك JWT محلياً
  const user = await deps.getUser(req.token);
  if (!user) throw new AppError('unauthenticated');

  // 2) التفويض بصفة المستخدم (يشمل الصلاحية وقواعد العملية والتكرار)
  const auth = await deps.authorize(req.token, {
    operation: req.operation,
    centerId: req.centerId,
    payload: req.payload,
    idempotencyKey: req.idempotencyKey,
  });
  if (auth.status === 'succeeded') {
    // نفس المفتاح نُفذ سابقاً: النتيجة المخزنة، دون تنفيذ ثانٍ. (كلمة المرور المؤقتة لا تُخزَّن ولا تُعاد.)
    return { replay: true, data: auth.result ?? {} };
  }

  // 3) الحجز الذري مع إعادة فحص الصلاحية وقت التنفيذ
  const claim = await deps.claim(auth.intent_id, user.id, req.payload);
  if (!claim.claimed) {
    const code = CLAIM_REASON_TO_CODE[claim.reason ?? ''] ?? 'invalid_state';
    throw new AppError(code, { reason: claim.reason, detail: claim.detail });
  }

  // 4) التنفيذ الخارجي ثم الإكمال. أي فشل يختم النية failed ولا يُخفى.
  const ctx: OperationContext = {
    intentId: auth.intent_id,
    actorId: user.id,
    centerId: req.centerId,
    payload: req.payload,
    idempotencyKey: req.idempotencyKey,
    finish: (result) => deps.finish(auth.intent_id, result),
  };
  try {
    const outcome = await execute(ctx);
    return { replay: false, data: outcome.response };
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    await deps.fail(auth.intent_id, { stage: 'execute', message }).catch(() => {
      /* المصالحة الدورية تلتقط النية العالقة في executing */
    });
    if (error instanceof AppError) throw error;
    throw new AppError('internal', { stage: 'execute' });
  }
}
