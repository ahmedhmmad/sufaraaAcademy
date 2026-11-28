import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { sendSubscriptionConfirmation } from './subscription-email';

const confirmation = {
  email: 'student@example.test',
  courseName: 'القراءة العربية',
  activatedAt: new Date('2026-11-26T10:00:00Z'),
  learningPath: '/learn/my-courses',
  language: 'ar' as const,
};

const request = vi.fn<typeof fetch>();

beforeEach(() => {
  request.mockReset();
  vi.stubGlobal('fetch', request);
  vi.stubEnv('SENDPULSE_API_KEY', 'test-key');
  vi.stubEnv('SENDPULSE_FROM_EMAIL', 'academy@example.test');
  vi.stubEnv('SENDPULSE_FROM_NAME', 'Academy');
  vi.stubEnv('NEXT_PUBLIC_SITE_URL', 'https://academy.example.test');
});

afterEach(() => {
  vi.unstubAllEnvs();
  vi.unstubAllGlobals();
});

describe('subscription confirmation by email', () => {
  it('sends one localized confirmation and returns the provider receipt ID', async () => {
    request.mockResolvedValue(Response.json({ result: true, id: 'message-id' }));
    expect(await sendSubscriptionConfirmation(confirmation)).toEqual({ status: 'accepted', messageId: 'message-id' });
    expect(request).toHaveBeenCalledTimes(1);
    const [url, options] = request.mock.calls[0]!;
    expect(url).toBe('https://api.sendpulse.com/smtp/emails');
    expect(options?.headers).toMatchObject({ authorization: 'Bearer test-key' });
    expect(JSON.parse(String(options?.body)).email).toMatchObject({
      from: { email: 'academy@example.test', name: 'Academy' },
      to: [{ email: 'student@example.test' }],
      subject: 'تأكيد تفعيل الاشتراك',
      text: expect.stringMatching(/القراءة العربية[\s\S]*https:\/\/academy\.example\.test\/elrean\/my-courses/),
    });
  });

  it('does not send with missing configuration or a link outside the academy site', async () => {
    expect(await sendSubscriptionConfirmation({ ...confirmation, learningPath: '//other.example.test' }))
      .toEqual({ status: 'invalid_message' });
    vi.stubEnv('SENDPULSE_API_KEY', '');
    expect(await sendSubscriptionConfirmation(confirmation)).toEqual({ status: 'not_configured' });
    expect(request).not.toHaveBeenCalled();
  });

  it('distinguishes throttling, definitive rejection and ambiguous outcomes', async () => {
    request
      .mockResolvedValueOnce(new Response(null, { status: 429 }))
      .mockResolvedValueOnce(new Response(null, { status: 422 }))
      .mockResolvedValueOnce(new Response(null, { status: 503 }))
      .mockResolvedValueOnce(Response.json({ result: true }))
      .mockRejectedValueOnce(new Error('Connection closed'));
    expect(await sendSubscriptionConfirmation(confirmation)).toEqual({ status: 'rate_limited', httpStatus: 429 });
    expect(await sendSubscriptionConfirmation(confirmation)).toEqual({ status: 'rejected', httpStatus: 422 });
    for (let attempt = 0; attempt < 3; attempt++) {
      expect(await sendSubscriptionConfirmation(confirmation)).toEqual({ status: 'unknown' });
    }
    expect(request).toHaveBeenCalledTimes(5);
  });
});
