import { randomBytes } from 'node:crypto';
import { describe, expect, it } from 'vitest';
// @ts-expect-error وحدة JS للسكربتات (بلا أنواع)
import * as js from '../../../../scripts/lib/pii.mjs';
import * as ts from './pii';

const K = randomBytes(32).toString('base64');

describe('سكربتات Node وخادم التطبيق يستعملان الصيغة نفسها', () => {
  it('الخادم يفك ما يشفّره السكربت', () => expect(ts.decryptPii(js.encryptPii('29001011234567', K), K)).toBe('29001011234567'));
  it('والسكربت يفك ما يشفّره الخادم', () => expect(js.decryptPii(ts.encryptPii('A1234567', K), K)).toBe('A1234567'));
  it('وبصمة منع التكرار واحدة، وتختلف بالمفتاح', () => {
    expect(js.hashNationalId('29001011234567', K)).toBe(ts.hashNationalId('29001011234567', K));
    expect(ts.hashNationalId('29001011234567', K)).toMatch(/^[0-9a-f]{64}$/);
    expect(ts.hashNationalId('29001011234567', randomBytes(32).toString('base64'))).not.toBe(ts.hashNationalId('29001011234567', K));
  });
  it('والتطبيع وآخر أربع متطابقان', () => {
    expect(js.normalizeNationalId(' 290-01 ')).toBe(ts.normalizeNationalId(' 290-01 '));
    expect(js.lastFour('29001011234567')).toBe(ts.lastFour('29001011234567'));
    expect(() => js.normalizeNationalId('****4567')).toThrow();
  });
});
