import { afterEach, describe, expect, it, vi } from 'vitest';
import { deliver, refreshStatuses } from './wa-messages';
import { fetchBatch, sendBatch } from './sendwhats';

const cfg = { url: 'http://sw.test', key: 'k' };
const msgs = [{ id: 'm1', phone: '+1', text: 'أ', batch: 'b1' }, { id: 'm2', phone: '+2', text: 'ب', batch: 'b1' }, { id: 'm3', phone: '+3', text: 'ج', batch: 'b2' }];
const reply = (status: number, json: unknown) => new Response(JSON.stringify(json), { status });
function fakeAdmin(open: unknown[] = []) {
  const calls: [string, Record<string, unknown> | undefined][] = [];
  const rpc = vi.fn(async (name: string, args?: Record<string, unknown>) => { calls.push([name, args]); return { data: name === 'admin_wa_open_batches' ? open : 1, error: null }; });
  return { admin: { rpc } as unknown as Parameters<typeof deliver>[0], calls };
}
afterEach(() => vi.unstubAllGlobals());

describe('إرسال رسائل الواتساب (spec/131)', () => {
  it('المهلة والخطأ الداخلي غير مؤكدين، ورفض الاتصال والرقم المفصول فشل', async () => {
    const one = [{ externalId: 'x', phone: '+1', text: 'ن' }];
    vi.stubGlobal('fetch', vi.fn(async () => { throw Object.assign(new Error('t'), { name: 'TimeoutError' }); }));
    expect(await sendBatch(cfg, 'b', one)).toMatchObject({ ok: false, unconfirmed: true });
    vi.stubGlobal('fetch', vi.fn(async () => reply(502, {})));
    expect(await sendBatch(cfg, 'b', one)).toMatchObject({ ok: false, unconfirmed: true });
    vi.stubGlobal('fetch', vi.fn(async () => { throw new TypeError('fetch failed', { cause: { code: 'ECONNREFUSED' } }); }));
    expect(await sendBatch(cfg, 'b', one)).not.toHaveProperty('unconfirmed');
    vi.stubGlobal('fetch', vi.fn(async () => reply(409, { message: 'WhatsApp number is disconnected' })));
    expect(await sendBatch(cfg, 'b', one)).not.toHaveProperty('unconfirmed');
  });
  it('حالة الدفعة: موجودة، أو لا تعرفها الخدمة، أو تعذّر السؤال', async () => {
    vi.stubGlobal('fetch', vi.fn(async () => reply(404, {})));
    expect(await fetchBatch(cfg, 'b')).toEqual({ state: 'missing' });
    vi.stubGlobal('fetch', vi.fn(async () => reply(500, {})));
    expect(await fetchBatch(cfg, 'b')).toEqual({ state: 'error' });
  });
  it('كل دفعة وحدها، ونتيجتها تُسجَّل', async () => {
    let n = 0;
    vi.stubGlobal('fetch', vi.fn(async () => (++n === 1 ? reply(202, { queued: 1, rejected: [{ externalId: 'm2', reason: 'bad' }] }) : reply(409, { message: 'WhatsApp number is x' }))));
    const { admin, calls } = fakeAdmin();
    expect(await deliver(admin, cfg, msgs)).toMatchObject({ queued: 1, rejected: 1, failed: 1, unconfirmed: 0 });
    expect(calls.map((c) => [c[0], c[1]?.p_batch, c[1]?.p_unconfirmed])).toEqual([['admin_wa_result', 'b1', false], ['admin_wa_result', 'b2', false]]);
  });
  it('بلا مفتاح: تُسجَّل فاشلة بسببها ولا يُستدعى شيء', async () => {
    const f = vi.fn(); vi.stubGlobal('fetch', f);
    const { admin } = fakeAdmin();
    expect(await deliver(admin, null, msgs)).toMatchObject({ queued: 0, failed: 3 });
    expect(f).not.toHaveBeenCalled();
  });
  it('تحديث الحالات: ما لا تعرفه الخدمة يُحسم، ودفعة الكتاب بدالتها، والتوقف لا يغيّر شيئاً', async () => {
    vi.stubGlobal('fetch', vi.fn(async (u: string) => (u.endsWith('gone') ? reply(404, {}) : reply(200, { messages: [] }))));
    const a = fakeAdmin([{ batch: 'gone', letter: null }, { batch: 'L1', letter: 'l' }, { batch: 'W1', letter: null }]);
    await refreshStatuses(a.admin, cfg);
    expect(a.calls.map((c) => c[0])).toEqual(['admin_wa_open_batches', 'admin_wa_missing', 'admin_letter_wa_sync', 'admin_wa_sync']);
    vi.stubGlobal('fetch', vi.fn(async () => { throw new Error('ECONNREFUSED'); }));
    const b = fakeAdmin([{ batch: 'W1', letter: null }]);
    expect(await refreshStatuses(b.admin, cfg)).toEqual({ updated: 0, unreachable: 1 });
    expect(b.calls).toHaveLength(1);
    const broken = { rpc: async () => ({ data: null, error: { message: 'x' } }) } as unknown as Parameters<typeof deliver>[0];
    await expect(refreshStatuses(broken, cfg)).rejects.toThrow('x');
  });
});
