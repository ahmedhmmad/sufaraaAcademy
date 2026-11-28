import type { Metadata } from 'next';
import { PublicLanding } from '@/components/learning/PublicLanding';
import { publishedLearningCourses } from '@/lib/server/learning-catalog';

const arabicMetadata: Metadata = {
  title: { absolute: 'أكاديمية سفراء القرآن' },
  description: 'أكاديمية سفراء القرآن لتعليم القرآن الكريم وعلومه',
};

type LandingPageProps = { searchParams: Promise<{ lang?: string }> };

export async function generateMetadata({ searchParams }: LandingPageProps): Promise<Metadata> {
  return (await searchParams).lang === 'en' ? {
    title: { absolute: 'Sufaraa Al-Quran Academy' },
    description: 'Explore courses in Quran recitation, Tajweed, and Quranic studies.',
  } : arabicMetadata;
}

export default async function LandingPage({ searchParams }: LandingPageProps) {
  const [{ lang }, courses] = await Promise.all([searchParams, publishedLearningCourses().catch(() => null)]);
  return <PublicLanding courses={courses ?? []} english={lang === 'en'} unavailable={courses === null} />;
}
