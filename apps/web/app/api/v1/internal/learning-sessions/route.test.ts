import { afterEach, beforeEach, expect, it, vi } from 'vitest';
import { createAdminClient } from '@/lib/server/admin-client';
import { getBatch, sendBatch, sendWhatsConfig } from '@/lib/server/sendwhats';
import { POST } from './route';

vi.mock('@/lib/server/admin-client', () => ({ createAdminClient: vi.fn() }));
vi.mock('@/lib/server/sendwhats', () => ({ getBatch: vi.fn(), sendBatch: vi.fn(), sendWhatsConfig: vi.fn() }));

const secret = 'example-cron-secret-of-adequate-length';
const rpc = vi.fn();
const job = { id: 'job', phone: '+2010000000', timezone: 'Europe/Paris', batch: 'learn-batch', attempt: 1,
  kind: 'student_hour', course: 'Reading', start: '2026-11-29T12:00:00Z' };

function request(key = secret) {
  return new Request('http://localhost/api/v1/internal/learning-sessions', { method: 'POST', headers: { 'x-cron-secret': key } });
}

beforeEach(() => {
  vi.resetAllMocks();
  vi.stubEnv('SUBSCRIPTION_EMAIL_CRON_SECRET', secret);
  vi.stubEnv('LEARNING_TEAMS_TENANT_ID', '');
  vi.mocked(createAdminClient).mockReturnValue({ rpc } as unknown as ReturnType<typeof createAdminClient>);
  vi.mocked(sendWhatsConfig).mockReturnValue({ key: 'test', url: 'http://localhost' });
});
afterEach(() => vi.unstubAllEnvs());

it('does not process the queue for an unauthorized request', async () => {
  expect((await POST(request('invalid'))).status).toBe(403);
  expect(rpc).not.toHaveBeenCalled();
});

it('hands a due reminder to SendWhats using its recipient timezone and stable IDs', async () => {
  rpc.mockResolvedValue({ data: null }).mockResolvedValueOnce({ data: job });
  vi.mocked(sendBatch).mockResolvedValue({ ok: true, queued: 1, alreadyKnown: 0, rejected: [] });
  expect((await POST(request())).status).toBe(200);
  expect(sendBatch).toHaveBeenCalledWith(expect.anything(), job.batch, [{
    externalId: job.batch, phone: job.phone, text: expect.stringContaining('Europe/Paris'),
  }]);
  expect(rpc).toHaveBeenCalledWith('admin_learning_whatsapp_finish', { p_id: job.id, p_attempt: 1, p_status: 'accepted' });
});

it('reconciles a known delivery after an uncertain handoff without sending again', async () => {
  rpc.mockResolvedValue({ data: null }).mockResolvedValueOnce({ data: { ...job, attempt: 2 } });
  vi.mocked(getBatch).mockResolvedValue([{ externalId: job.batch, status: 'delivered', sentAt: null, deliveredAt: null, error: null }]);
  await POST(request());
  expect(sendBatch).not.toHaveBeenCalled();
  expect(rpc).toHaveBeenCalledWith('admin_learning_whatsapp_finish', { p_id: job.id, p_attempt: 2, p_status: 'accepted' });
});
