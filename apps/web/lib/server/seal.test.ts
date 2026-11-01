import { generateKeyPairSync } from 'node:crypto';
import { beforeEach, describe, expect, it } from 'vitest';
import { canonicalJson, publicKeys, sealPayload, verifySeal, type SealPayload } from './seal';

const key = () => generateKeyPairSync('ed25519').privateKey.export({ format: 'der', type: 'pkcs8' }).toString('base64');
const p: SealPayload = { serial: 'SQA-2026-000001', student_display_name: 'طالب', kind: 'course_completion', related: 'التجويد', issued_at: '2026-11-01T00:00:00.000Z', center_code: 'CA', pdf_sha256: 'a'.repeat(64), key_id: 'k1' };

beforeEach(() => {
  process.env.CERT_SEAL_KEY = key();
  process.env.CERT_SEAL_KEY_ID = 'k1';
  delete process.env.CERT_SEAL_PUBLIC_KEYS;
});

describe('ختم الشهادات (Ed25519)', () => {
  it('JSON قانوني بمفاتيح مرتبة', () => {
    expect(canonicalJson({ b: 1, a: [2, { d: 3, c: 4 }] })).toBe('{"a":[2,{"c":4,"d":3}],"b":1}');
  });
  it('الختم يُتحقق منه بالمفتاح العام', () => {
    expect(verifySeal(p, sealPayload(p))).toBe(true);
  });
  it('أي تغيير في الحمولة (البصمة أو الاسم) يُبطل الختم', () => {
    const s = sealPayload(p);
    expect(verifySeal({ ...p, pdf_sha256: 'b'.repeat(64) }, s)).toBe(false);
    expect(verifySeal({ ...p, student_display_name: 'آخر' }, s)).toBe(false);
  });
  it('AC-8.5: تدوير المفتاح لا يكسر الشهادات القديمة', () => {
    const old = sealPayload(p);
    const oldPub = publicKeys().k1!;
    process.env.CERT_SEAL_KEY = key();
    process.env.CERT_SEAL_KEY_ID = 'k2';
    process.env.CERT_SEAL_PUBLIC_KEYS = JSON.stringify({ k1: oldPub });
    expect(verifySeal(p, old)).toBe(true);
    const fresh = { ...p, key_id: 'k2' };
    expect(verifySeal(fresh, sealPayload(fresh))).toBe(true);
  });
  it('معرّف مفتاح غير معروف: غير صالح', () => {
    expect(verifySeal({ ...p, key_id: 'zz' }, sealPayload(p))).toBe(false);
  });
});
