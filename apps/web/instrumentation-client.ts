import type { captureRouterTransitionStart } from '@sentry/nextjs';
import { measureRosterOpening } from '@/lib/roster-timing';

if (location.pathname === '/' && location.hash === '#roster-timing') measureRosterOpening();

const monitoring = process.env.NEXT_PUBLIC_SENTRY_DSN ? import('@/lib/sentry-browser') : undefined;

export const onRouterTransitionStart: typeof captureRouterTransitionStart = (...args) => {
  if (monitoring) void monitoring.then(({ captureTransition }) => captureTransition(...args));
};
