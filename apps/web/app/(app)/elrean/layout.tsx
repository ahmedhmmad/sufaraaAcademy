import type { ReactNode } from 'react';
import { can } from '@/lib/me';
import { requireSession } from '@/lib/server/session';
import { LearningNavigation } from './LearningNavigation';

export default async function LearningLayout({ children }: { children: ReactNode }) {
  const { me } = await requireSession();
  return (
    <div className="mx-auto max-w-6xl space-y-7 pb-10">
      <LearningNavigation administrator={can(me, 'settings.manage')} />
      {children}
    </div>
  );
}
