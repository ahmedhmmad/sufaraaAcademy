import { describe, expect, it } from 'vitest';
import { jwtClaims } from './jwt';

const b64 = (o: object) => Buffer.from(JSON.stringify(o)).toString('base64url');

describe('jwtClaims', () => {
  it('يقرأ aal و session_id و sub', () => {
    const t = `${b64({ alg: 'HS256' })}.${b64({ aal: 'aal2', session_id: 's-1', sub: 'u-1' })}.sig`;
    expect(jwtClaims(t)).toEqual({ aal: 'aal2', session_id: 's-1', sub: 'u-1' });
  });
  it('توكن تالف: لا مطالبات (لا استثناء)', () => {
    expect(jwtClaims('not-a-jwt')).toEqual({});
    expect(jwtClaims('a.@@@.c')).toEqual({});
  });
  it('يتجاهل الأنواع غير النصية', () => {
    expect(jwtClaims(`x.${b64({ aal: 2, session_id: null })}.y`)).toEqual({ aal: undefined, session_id: undefined, sub: undefined });
  });
});
