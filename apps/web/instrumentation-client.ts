// تهيئة Sentry في المتصفح. لا تسجيل جلسات (Replay) ولا بيانات شخصية: الطلاب قاصرون.
import * as Sentry from '@sentry/nextjs';
import { scrubEvent } from '@/lib/sentry-scrub';
import { measureRosterOpening } from '@/lib/roster-timing';

if (location.pathname === '/' && location.hash === '#roster-timing') measureRosterOpening();

if (process.env.NEXT_PUBLIC_SENTRY_DSN) {
  Sentry.init({
    dsn: process.env.NEXT_PUBLIC_SENTRY_DSN,
    environment: process.env.NEXT_PUBLIC_SENTRY_ENVIRONMENT ?? process.env.NODE_ENV,
    sendDefaultPii: false,
    tracesSampleRate: 0,
    replaysSessionSampleRate: 0,
    replaysOnErrorSampleRate: 0,
    beforeSend: (event) => scrubEvent(event),
    beforeBreadcrumb: (breadcrumb) => scrubEvent(breadcrumb),
  });
}

export const onRouterTransitionStart = Sentry.captureRouterTransitionStart;
