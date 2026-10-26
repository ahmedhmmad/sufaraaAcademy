// تهيئة Sentry لخادم Node (Admin API والمكونات الخادمية). تعمل فقط عند ضبط SENTRY_DSN.
// كل حدث يمر بـ scrubEvent: لا بيانات شخصية تصل Sentry (docs/ops/monitoring.md).
import * as Sentry from '@sentry/nextjs';
import { scrubEvent } from '@/lib/sentry-scrub';

if (process.env.SENTRY_DSN) {
  Sentry.init({
    dsn: process.env.SENTRY_DSN,
    environment: process.env.SENTRY_ENVIRONMENT ?? process.env.NODE_ENV,
    sendDefaultPii: false,
    tracesSampleRate: Number(process.env.SENTRY_TRACES_SAMPLE_RATE ?? 0),
    beforeSend: (event) => scrubEvent(event),
    beforeBreadcrumb: (breadcrumb) => scrubEvent(breadcrumb),
  });
}
