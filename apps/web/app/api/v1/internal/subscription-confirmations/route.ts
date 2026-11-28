import { timingSafeEqual } from 'node:crypto';
import { NextResponse } from 'next/server';
import { createAdminClient } from '@/lib/server/admin-client';
import { sendSubscriptionConfirmation } from '@/lib/server/subscription-email';

export const runtime = 'nodejs';
export const maxDuration = 60;

type Claim = {
  attempt_id: string;
  email: string;
  course_name: string;
  activated_at: string;
  learning_path: string;
  language: 'ar' | 'en';
};

export async function POST(request: Request) {
  const secret = Buffer.from(process.env.SUBSCRIPTION_EMAIL_CRON_SECRET?.trim() ?? '');
  const provided = Buffer.from(request.headers.get('x-cron-secret') ?? '');
  if (secret.length < 24 || provided.length !== secret.length || !timingSafeEqual(secret, provided)) {
    return NextResponse.json({ code: 'forbidden' }, { status: 403 });
  }
  if (!process.env.SENDPULSE_API_KEY?.trim() || !process.env.SENDPULSE_FROM_EMAIL?.trim()) {
    return NextResponse.json({ code: 'sendpulse_not_configured' }, { status: 503 });
  }

  const admin = createAdminClient();
  let accepted = 0;
  for (let i = 0; i < 3; i++) {
    const { data, error } = await admin.rpc('admin_claim_subscription_confirmation');
    if (error) return NextResponse.json({ code: 'claim_failed', accepted }, { status: 500 });
    const item = data as Claim | null;
    if (!item) break;

    const result = await sendSubscriptionConfirmation({
      email: item.email,
      courseName: item.course_name,
      activatedAt: new Date(item.activated_at),
      learningPath: item.learning_path,
      language: item.language,
    });
    const deferred = result.status === 'rate_limited' || result.status === 'not_configured' ||
      (result.status === 'rejected' && (result.httpStatus === 401 || result.httpStatus === 403));
    const { data: finished, error: finishError } = await admin.rpc('admin_finish_subscription_confirmation', {
      p_attempt: item.attempt_id,
      p_status: deferred ? 'deferred' : result.status === 'invalid_message' ? 'rejected' : result.status,
      p_provider_id: 'messageId' in result ? result.messageId : null,
      p_http_status: 'httpStatus' in result ? result.httpStatus : null,
    });
    if (finishError || !finished) return NextResponse.json({ code: 'finish_failed', accepted }, { status: 500 });
    if (result.status === 'accepted') accepted++;
    if (deferred) {
      return NextResponse.json({ code: result.status, accepted }, { status: 503 });
    }
  }

  return NextResponse.json({ accepted });
}
