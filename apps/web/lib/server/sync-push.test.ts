import { generateKeyPairSync, sign } from 'node:crypto';
import { describe, expect, it } from 'vitest';
import { decodePublicKey, mergeResults, screenOps, signedMessage, syncPushBody, verifyOpSignature, type SyncOp } from './sync-push';

const USER = '11111111-1111-4111-8111-111111111111';
const { publicKey, privateKey } = generateKeyPairSync('ed25519');
const raw = publicKey.export({ format: 'der', type: 'spki' }).subarray(-32);

function op(id: string, payload: string, user = USER): SyncOp {
  const signature = sign(null, signedMessage(id, user, payload), privateKey).toString('base64');
  return { op_id: id, op_type: 'work.create', payload, signature };
}

describe('sync push (F2)', () => {
  const a = op('0e000000-0000-4000-8000-000000000001', '{"p_kind":"review"}');

  it('صيغة الرسالة الموقَّعة نفسها في التطبيق (local_views_test.dart)', () => {
    expect(signedMessage('a', 'b', '{}').toString('utf8')).toBe('a\nb\n44136fa355b3678a1146ad16f7e8649e94fb4fc21fe77e8310c060f61caaff8a');
  });

  it('يقبل توقيع الجهاز الصحيح', () => {
    expect(verifyOpSignature(a, USER, raw)).toBe(true);
  });

  it('يرفض حمولة عُدّلت بعد التوقيع، أو مستخدماً آخر (S10)', () => {
    expect(verifyOpSignature({ ...a, payload: '{"p_kind":"new_memorization"}' }, USER, raw)).toBe(false);
    expect(verifyOpSignature(a, '22222222-2222-4222-8222-222222222222', raw)).toBe(false);
  });

  it('يقرأ المفتاح العام من bytea بصيغة PostgREST أو base64', () => {
    expect(decodePublicKey(`\\x${raw.toString('hex')}`)?.equals(raw)).toBe(true);
    expect(decodePublicKey(raw.toString('base64'))?.equals(raw)).toBe(true);
    expect(decodePublicKey('\\xabcd')).toBeNull();
  });

  it('يرسل الصحيح بترتيبه ويحجز المرفوض محلياً بموضعه', () => {
    const bad = { ...op('0e000000-0000-4000-8000-000000000002', '{"x":1}'), payload: '{"x":2}' };
    const arr = op('0e000000-0000-4000-8000-000000000003', '[1]');
    const c = op('0e000000-0000-4000-8000-000000000004', '{"p_kind":"reading"}');
    const ops = [a, bad, arr, c];
    const { forward, local } = screenOps(ops, USER, raw);
    expect(forward.map((f) => f.op_id)).toEqual([a.op_id, c.op_id]);
    const merged = mergeResults(ops, local, [
      { op_id: a.op_id, status: 'applied' },
      { op_id: c.op_id, status: 'duplicate' },
    ]);
    expect(merged.map((m) => m.status)).toEqual(['applied', 'invalid', 'invalid', 'duplicate']);
  });

  it('حد الدفعة 100 عملية', () => {
    const many = Array.from({ length: 101 }, () => a);
    expect(syncPushBody.safeParse({ device_id: USER, ops: many }).success).toBe(false);
  });
});
