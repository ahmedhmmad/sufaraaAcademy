import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { NextRequest } from 'next/server';
import { VIEW_AS_COOKIE } from './lib/view-as';
import { config, middleware } from './middleware';

vi.mock('@supabase/ssr', () => ({
  createServerClient: () => ({ auth: { getUser: async () => ({ data: { user: null } }) } }),
}));

const publicHost = 'https://sufaraa.example';
const appHost = 'https://app.sufaraa.example';

function request(origin: string, path: string) {
  return new NextRequest(origin + path, { headers: { host: new URL(origin).host } });
}

describe('public learning and academy management hosts', () => {
  beforeEach(() => vi.stubEnv('PUBLIC_APP_URL', appHost));
  afterEach(() => vi.unstubAllEnvs());

  it.each(['/', '/elrean/catalog', '/elrean/catalog/C01?lang=en'])('serves %s on the public host', async (path) => {
    const response = await middleware(request(publicHost, path));
    expect(response.headers.get('x-middleware-next')).toBe('1');
  });

  it('moves old catalogue links to the public site while preserving language', async () => {
    const response = await middleware(request(appHost, '/elrean/catalog/C01?lang=en'));
    expect(response.headers.get('location')).toBe(publicHost + '/elrean/catalog/C01?lang=en');
  });

  it.each(['/elrean/catalog/manage', '/elrean/schedule/manage?circle=example', '/elrean/settings'])('sends %s to the app and requires sign-in there', async (path) => {
    const response = await middleware(request(publicHost, path));
    expect(response.headers.get('location')).toBe(appHost + path);
    const appResponse = await middleware(request(appHost, path));
    expect(new URL(appResponse.headers.get('location')!).pathname).toBe('/login');
  });

  it('preserves the course application through sign-in', async () => {
    const response = await middleware(request(appHost, '/elrean/apply/C01'));
    expect(response.headers.get('location')).toBe(appHost + '/login?continue=apply-C01');
  });
});

describe('«عرض ك» (spec/118): الوسيط أثناء المعاينة', () => {
  const viewing = (path: string, method = 'GET') =>
    new NextRequest(appHost + path, { method, headers: { host: new URL(appHost).host, cookie: 'view_as=s1' } });

  it.each(['/students', '/api/v1/users'])('يمنع الكتابة على %s', async (path) => {
    const response = await middleware(viewing(path, 'POST'));
    expect(response.status).toBe(403);
    expect((await response.json()).details.reason).toBe('view_as_read_only');
  });

  it('ويمرر القراءة من /api', async () => {
    expect((await middleware(viewing('/api/v1/pdf'))).headers.get('x-middleware-next')).toBe('1');
  });

  it('وتُمسح المعاينة مع انتهاء جلسة المدير', async () => {
    const response = await middleware(viewing('/students'));
    expect(new URL(response.headers.get('location')!).pathname).toBe('/login');
    expect(response.cookies.get('view_as')?.value).toBe('');
  });

  it('اسم الكوكي في matcher هو نفسه في الكود', () => {
    expect(JSON.stringify(config.matcher)).toContain(`"key":"${VIEW_AS_COOKIE}"`);
  });
});
