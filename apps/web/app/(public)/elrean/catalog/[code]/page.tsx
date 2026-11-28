import Link from 'next/link';
import { notFound } from 'next/navigation';
import { btnPrimary, Card, PageHeader } from '@/components/ui';
import { courseCode, coursePresentation, coursePrice } from '@/lib/learning-catalog';
import { publishedLearningCourses } from '@/lib/server/learning-catalog';

const language = { ar: ['العربية','Arabic'], en: ['الإنجليزية','English'], both: ['العربية والإنجليزية','Arabic and English'] };
const method = { live: ['لقاءات مباشرة','Live sessions'], self: ['تعلّم ذاتي','Self-paced'], mixed: ['تعلّم ذاتي ولقاءات مباشرة','Self-paced and live'] };

export default async function CoursePage({ params, searchParams }: { params: Promise<{ code: string }>; searchParams: Promise<{ lang?: string }> }) {
  const { code } = await params;
  if (!courseCode.test(code)) notFound();
  const english = (await searchParams).lang === 'en';
  const course = (await publishedLearningCourses()).find((item) => item.code === code);
  if (!course) notFound();
  const display = coursePresentation(course, english);
  const i = display.lang === 'en' ? 1 : 0;
  return (
    <div dir={display.direction} lang={display.lang} className="space-y-5">
      <Link href={english ? '/elrean/catalog?lang=en' : '/elrean/catalog'} className="text-sm font-bold text-navy underline">{english ? 'All courses' : 'العودة إلى الكتالوج'}</Link>
      <PageHeader title={display.title} />
      <Card>
        <p className="whitespace-pre-line leading-relaxed">{display.description}</p>
        <dl className="mt-5 grid gap-4 border-t border-line pt-4 text-sm sm:grid-cols-3">
          <div><dt className="text-ink-muted">{i ? 'Teaching language' : 'لغة التدريس'}</dt><dd className="font-bold text-navy">{language[course.language][i]}</dd></div>
          <div><dt className="text-ink-muted">{i ? 'Format' : 'طريقة التعلّم'}</dt><dd className="font-bold text-navy">{method[course.mode][i]}</dd></div>
          <div><dt className="text-ink-muted">{i ? 'Subscription' : 'الاشتراك'}</dt><dd className="font-bold text-navy">{coursePrice(course, Boolean(i))}</dd></div>
        </dl>
      </Card>
      <Card title={i ? 'Course outline' : 'محاور الدورة'}><p className="whitespace-pre-line leading-relaxed">{display.outline}</p></Card>
      <Link href={`/elrean/apply/${code}`} className={btnPrimary}>{i ? 'Apply for this course' : 'طلب الالتحاق بالدورة'}</Link>
    </div>
  );
}
