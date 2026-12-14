import { afterEach, describe, expect, it, vi } from 'vitest';
import { GET } from './route';

vi.mock('@/lib/server/config', () => ({
  supabasePublicConfig: () => ({url:'https://db.test',anonKey:'public'}),
  supabaseServerUrl: () => 'https://internal.test',
}));

afterEach(() => {
  vi.unstubAllEnvs();
  vi.unstubAllGlobals();
});
describe('mobile release config', () => {
  it('exposes only public release fields and honors emergency maintenance', async () => {
    vi.stubEnv('MAINTENANCE','true');
    vi.stubGlobal('fetch',vi.fn(async()=>Response.json({
      latest_app_version:'1.5.0',min_app_version:'1.4.8',maintenance:false,
      release_notes:'تحسينات', changed_by:'private',supabase_url:'bad',
    })));
    const response=await GET();
    expect(response.headers.get('Cache-Control')).toBe('no-store');
    const config=await response.json();
    expect(config).toMatchObject({maintenance:true,min_app_version:'1.4.8',latest_app_version:'1.5.0',
      release_notes:'تحسينات',supabase_url:'https://db.test'});
    expect(config).not.toHaveProperty('changed_by');
  });
  it('works before the policy migration is installed', async()=>{
    vi.stubEnv('MIN_APP_VERSION','1.4.1');
    vi.stubGlobal('fetch',vi.fn(async()=>new Response('',{status:404})));
    const config=await (await GET()).json();
    expect(config.min_app_version).toBe('1.4.1');
    expect(config.latest_app_version).toBe('0.0.0');
  });
});