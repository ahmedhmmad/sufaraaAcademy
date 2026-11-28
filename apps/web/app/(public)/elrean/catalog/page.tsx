import { PublicCourseListing } from '@/components/learning/PublicLearning';
import { publishedLearningCourses } from '@/lib/server/learning-catalog';

export const metadata = { title: 'كتالوج دورات التعلّم' };

export default async function CatalogPage({ searchParams }: { searchParams: Promise<{ lang?: string }> }) {
  const [{ lang }, courses] = await Promise.all([searchParams, publishedLearningCourses().catch(() => null)]);
  return <PublicCourseListing courses={courses ?? []} english={lang === 'en'} unavailable={courses === null} />;
}
