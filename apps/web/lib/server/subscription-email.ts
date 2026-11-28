import { siteBase } from '@/lib/letter-message';

interface SubscriptionConfirmation {
  email: string;
  courseName: string;
  activatedAt: Date;
  learningPath: string;
  language: 'ar' | 'en';
}

type ConfirmationResult =
  | { status: 'accepted'; messageId: string }
  | { status: 'not_configured' | 'invalid_message' | 'unknown' }
  | { status: 'rejected' | 'rate_limited'; httpStatus: number };

/** Call after activation from the subscription outbox, once per confirmation. */
export async function sendSubscriptionConfirmation(input: SubscriptionConfirmation): Promise<ConfirmationResult> {
  const key = process.env.SENDPULSE_API_KEY?.trim();
  const fromEmail = process.env.SENDPULSE_FROM_EMAIL?.trim();
  if (!key || !fromEmail) return { status: 'not_configured' };

  const site = siteBase();
  if (!URL.canParse(site) || !URL.canParse(input.learningPath, site)) return { status: 'invalid_message' };
  const origin = new URL(site);
  const link = new URL(input.learningPath === '/learn/my-courses' ? '/elrean/my-courses' : input.learningPath, origin);
  if (link.origin !== origin.origin || !Number.isFinite(input.activatedAt.getTime())) {
    return { status: 'invalid_message' };
  }

  const english = input.language === 'en';
  const fromName = process.env.SENDPULSE_FROM_NAME?.trim() || 'أكاديمية سفراء القرآن';
  const date = new Intl.DateTimeFormat(english ? 'en-GB' : 'ar-EG', {
    dateStyle: 'long',
    timeZone: 'Africa/Cairo',
  }).format(input.activatedAt);
  const subject = english ? 'Your subscription is active' : 'تأكيد تفعيل الاشتراك';
  const message = english
    ? `Your subscription to ${input.courseName} was activated on ${date}.\nOpen My Courses: ${link.href}`
    : `تم تفعيل اشتراكك في «${input.courseName}» بتاريخ ${date}.\nافتح صفحة دوراتي: ${link.href}`;

  try {
    const response = await fetch('https://api.sendpulse.com/smtp/emails', {
      method: 'POST',
      headers: { authorization: `Bearer ${key}`, 'content-type': 'application/json' },
      body: JSON.stringify({
        email: {
          from: { email: fromEmail, name: fromName },
          to: [{ email: input.email }],
          subject,
          text: message,
        },
      }),
      cache: 'no-store',
      redirect: 'error',
      signal: AbortSignal.timeout(15_000),
    });
    if (response.status === 429) return { status: 'rate_limited', httpStatus: response.status };
    if (response.status >= 400 && response.status < 500 && response.status !== 408) {
      return { status: 'rejected', httpStatus: response.status };
    }
    if (!response.ok) return { status: 'unknown' };

    const outcome = await response.json() as { result?: boolean; id?: string } | null;
    if (outcome?.result === true && typeof outcome.id === 'string' && outcome.id) {
      return { status: 'accepted', messageId: outcome.id };
    }
  } catch {
    // The request might have reached SendPulse. Reconcile before attempting it again.
  }
  return { status: 'unknown' };
}
