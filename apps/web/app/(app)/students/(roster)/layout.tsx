import { notFound } from 'next/navigation';
import type { ReactNode } from 'react';
import { studentsView } from '@/lib/me';
import { requireSession } from '@/lib/server/session';
import { RosterCenters } from './RosterCenters';

export default async function RosterLayout({ children }: { children: ReactNode }) {
  const { supabase, me } = await requireSession();
  if (studentsView(me) === 'none') notFound();
  // The list layout survives circle, search and pagination changes within /students.
  const centers = supabase.from('centers').select('id, name').order('name').throwOnError()
    .then(({ data }) => data ?? []);
  return <RosterCenters centers={Promise.resolve(centers)}>{children}</RosterCenters>;
}
