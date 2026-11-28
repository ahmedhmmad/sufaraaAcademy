import { notFound } from 'next/navigation';
import { PublicCourseDetails } from '@/components/learning/PublicLearning';
import { courseCode } from '@/lib/learning-catalog';
import { publishedLearningCourses } from '@/lib/server/learning-catalog';

export default async function CoursePage({ params, searchParams }: {
  params: Promise<{ code: string }>; searchParams: Promise<{ lang?: string }>;
}) {
  const [{ code }, { lang }] = await Promise.all([params, searchParams]);
  if (!courseCode.test(code)) notFound();
  const course = (await publishedLearningCourses()).find((item) => item.code === code);
  if (!course) notFound();
  return <PublicCourseDetails course={course} english={lang === 'en'} />;
}
