import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { createAdminClient } from '@/lib/server/admin-client';
import { sendSubscriptionConfirmation } from '@/lib/server/subscription-email';
import { POST } from './route';

vi.mock('@/lib/server/admin-client', () => ({ createAdminClient: vi.fn() }));
vi.mock('@/lib/server/subscription-email', () => ({ sendSubscriptionConfirmation: vi.fn() }));

const envSecret = 'test-cron-secret-at-least-24-characters';
const rpc = vi.fn();
const send = vi.mocked(sendSubscriptionConfirmation);
const job = {
  attempt_id: 'attempt', email: 'student@example.test', course_name: 'Reading',
  activated_at: '2026-11-28T12:00:00Z', learning_path: '/learn/my-courses', language: 'en',
};

function request(secret = envSecret) {
  return new Request('http://localhost/api/v1/internal/subscription-confirmations', {
    method: 'POST', headers: { 'x-cron-secret': secret },
  });
}

beforeEach(() => {
  vi.resetAllMocks();
  vi.stubEnv('SUBSCRIPTION_EMAIL_CRON_SECRET', envSecret);
  vi.stubEnv('SENDPULSE_API_KEY', 'fake');
  vi.stubEnv('SENDPULSE_FROM_EMAIL', 'no-reply@example.test');
  vi.mocked(createAdminClient).mockReturnValue({ rpc } as unknown as ReturnType<typeof createAdminClient>);
});
afterEach(() => vi.unstubAllEnvs());

describe('subscription confirmation worker', () => {
  it('leaves the queue untouched without valid worker authorization or provider configuration', async () => {
    expect((await POST(request('invalid'))).status).toBe(403);
    vi.stubEnv('SENDPULSE_API_KEY', '');
    expect((await POST(request())).status).toBe(503);
    expect(rpc).not.toHaveBeenCalled();
  });

  it('records the provider receipt against the claimed attempt', async () => {
    rpc.mockResolvedValueOnce({ data: job }).mockResolvedValueOnce({ data: true }).mockResolvedValueOnce({ data: null });
    send.mockResolvedValueOnce({ status: 'accepted', messageId: 'provider-id' });
    const response = await POST(request());
    expect(await response.json()).toEqual({ accepted: 1 });
    expect(send).toHaveBeenCalledTimes(1);
    expect(rpc).toHaveBeenNthCalledWith(2, 'admin_finish_subscription_confirmation', {
      p_attempt: 'attempt', p_status: 'accepted', p_provider_id: 'provider-id', p_http_status: null,
    });
  });

  it('defers a rate limited attempt and stops claiming more work', async () => {
    rpc.mockResolvedValueOnce({ data: job }).mockResolvedValueOnce({ data: true });
    send.mockResolvedValueOnce({ status: 'rate_limited', httpStatus: 429 });
    expect((await POST(request())).status).toBe(503);
    expect(rpc).toHaveBeenCalledTimes(2);
    expect(rpc).toHaveBeenLastCalledWith('admin_finish_subscription_confirmation', {
      p_attempt: 'attempt', p_status: 'deferred', p_provider_id: null, p_http_status: 429,
    });
  });
});
