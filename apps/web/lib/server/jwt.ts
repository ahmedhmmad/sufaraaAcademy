// قراءة مطالبات JWT **بعد** أن تحقق منه خادم Auth (getUser). لا تحقق توقيع هنا: لا تُستعمل للهوية، بل لمستوى الجلسة ومعرّفها.
export interface SessionClaims {
  aal?: string;
  session_id?: string;
  sub?: string;
}

export function jwtClaims(token: string): SessionClaims {
  const part = token.split('.')[1];
  if (!part) return {};
  try {
    const json = Buffer.from(part.replace(/-/g, '+').replace(/_/g, '/'), 'base64').toString('utf8');
    const parsed: unknown = JSON.parse(json);
    if (!parsed || typeof parsed !== 'object') return {};
    const o = parsed as Record<string, unknown>;
    return {
      aal: typeof o.aal === 'string' ? o.aal : undefined,
      session_id: typeof o.session_id === 'string' ? o.session_id : undefined,
      sub: typeof o.sub === 'string' ? o.sub : undefined,
    };
  } catch {
    return {};
  }
}
