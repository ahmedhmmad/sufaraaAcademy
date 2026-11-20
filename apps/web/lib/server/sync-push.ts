// دفع طابور تطبيق المعلم (F2، spec/07 §2، spec/53): التحقق من توقيع الجهاز Ed25519 لكل عملية، ثم تطبيقها
// بتوكن المعلم نفسه عبر apply_sync_ops (Postgres لا يتحقق من Ed25519). المنطق كله في الدوال الحالية؛ هنا التوقيع فقط.
import { createHash, createPublicKey, verify } from 'node:crypto';
import { z } from 'zod';

export const MAX_OPS = 100;

export const syncPushBody = z
  .object({
    device_id: z.string().uuid(),
    ops: z
      .array(
        z
          .object({
            op_id: z.string().uuid(),
            op_type: z.string().min(1).max(64),
            /** الحمولة نصاً كما وقّعها الجهاز: الهاش على البايتات نفسها */
            payload: z.string().max(200_000),
            signature: z.string().min(1).max(200),
          })
          .strict(),
      )
      .max(MAX_OPS),
  })
  .strict();
export type SyncPushBody = z.infer<typeof syncPushBody>;
export type SyncOp = SyncPushBody['ops'][number];

/** الرسالة الموقَّعة: معرّف العملية، ثم المستخدم، ثم SHA-256 للحمولة (hex)، كل منها في سطر (07 §1). */
export function signedMessage(opId: string, userId: string, payload: string): Buffer {
  const hash = createHash('sha256').update(payload, 'utf8').digest('hex');
  return Buffer.from(`${opId}\n${userId}\n${hash}`, 'utf8');
}

const SPKI_ED25519_PREFIX = Buffer.from('302a300506032b6570032100', 'hex');

/** المفتاح العام كما يعيده PostgREST لعمود bytea (`\x…`) أو base64. */
export function decodePublicKey(raw: string): Buffer | null {
  const buf = raw.startsWith('\\x') ? Buffer.from(raw.slice(2), 'hex') : Buffer.from(raw, 'base64');
  return buf.length === 32 ? buf : null;
}

export function verifyOpSignature(op: SyncOp, userId: string, publicKey: Buffer): boolean {
  try {
    const key = createPublicKey({ key: Buffer.concat([SPKI_ED25519_PREFIX, publicKey]), format: 'der', type: 'spki' });
    const sig = Buffer.from(op.signature, 'base64');
    if (sig.length !== 64) return false;
    return verify(null, signedMessage(op.op_id, userId, op.payload), key, sig);
  } catch {
    return false;
  }
}

export interface OpResult {
  op_id: string;
  status: string;
  [k: string]: unknown;
}

/**
 * يفرز العمليات: الموقَّعة صحيحاً بحمولة JSON كائن تُرسل للتطبيق بترتيبها، والباقي `invalid` لا يصل للقاعدة.
 * يعيد ما يُرسل، ونتائج المرفوض محلياً بمواضعها ليُدمجا بالترتيب الأصلي.
 */
export function screenOps(ops: SyncOp[], userId: string, publicKey: Buffer) {
  const forward: { op_id: string; op_type: string; payload: unknown }[] = [];
  const local = new Map<string, OpResult>();
  for (const op of ops) {
    if (!verifyOpSignature(op, userId, publicKey)) {
      local.set(op.op_id, { op_id: op.op_id, status: 'invalid', error: { code: 'validation_failed', details: { reason: 'bad_signature' } } });
      continue;
    }
    let payload: unknown;
    try {
      payload = JSON.parse(op.payload);
    } catch {
      payload = null;
    }
    if (!payload || typeof payload !== 'object' || Array.isArray(payload)) {
      local.set(op.op_id, { op_id: op.op_id, status: 'invalid', error: { code: 'validation_failed', details: { reason: 'malformed_payload' } } });
      continue;
    }
    forward.push({ op_id: op.op_id, op_type: op.op_type, payload });
  }
  return { forward, local };
}

/** يدمج نتائج القاعدة مع المرفوض محلياً بترتيب العمليات كما أُرسلت. */
export function mergeResults(ops: SyncOp[], local: Map<string, OpResult>, remote: OpResult[]): OpResult[] {
  const byId = new Map(remote.map((r) => [r.op_id, r]));
  return ops.map((op) => local.get(op.op_id) ?? byId.get(op.op_id) ?? { op_id: op.op_id, status: 'skipped' });
}
