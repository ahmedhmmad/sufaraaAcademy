import type { Metadata } from 'next';
import { PublicCourseListing } from '@/components/learning/PublicLearning';
import { publishedLearningCourses } from '@/lib/server/learning-catalog';

export const metadata: Metadata = {
  title: { absolute: 'أكاديمية سفراء القرآن' },
  description: 'أكاديمية سفراء القرآن لتعليم القرآن الكريم وعلومه',
};

export default async function LandingPage({ searchParams }: { searchParams: Promise<{ lang?: string }> }) {
  const [{ lang }, courses] = await Promise.all([searchParams, publishedLearningCourses().catch(() => null)]);
  return <PublicCourseListing courses={courses ?? []} english={lang === 'en'} landing unavailable={courses === null} />;
}
