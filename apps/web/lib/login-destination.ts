import { courseCode } from './learning-catalog';

export function loginDestination(intent: string | null | undefined) {
  if (intent?.startsWith('apply-') && courseCode.test(intent.slice(6))) return `/elrean/apply/${intent.slice(6)}` as const;
  switch (intent) {
    case 'my-courses': return '/elrean/my-courses';
    case 'schedule': return '/elrean/schedule';
    case 'elrean': return '/elrean';
    case 'elrean-settings': return '/elrean/settings';
    case 'applications': return '/elrean/applications';
    default: return '/';
  }
}
