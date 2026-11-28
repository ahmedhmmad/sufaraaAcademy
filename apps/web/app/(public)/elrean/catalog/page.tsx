import Link from 'next/link';
import { Card, Empty, PageHeader } from '@/components/ui';
import { coursePresentation, coursePrice } from '@/lib/learning-catalog';
import { publishedLearningCourses } from '@/lib/server/learning-catalog';

export const metadata = { title: 'كتالوج دورات التعلّم' };

export default async function CatalogPage({ searchParams }: { searchParams: Promise<{ lang?: string }> }) {
  const english = (await searchParams).lang === 'en';
  const courses = await publishedLearningCourses();
  return (
    <div lang={english ? 'en' : 'ar'} dir={english ? 'ltr' : 'rtl'}>
      <PageHeader title={english ? 'Course catalogue' : 'كتالوج الدورات'}
        actions={<Link href={english ? '/elrean/catalog' : '/elrean/catalog?lang=en'} className="text-sm font-bold text-navy underline">{english ? 'العربية' : 'English'}</Link>} />
      {!courses.length ? <Empty>{english ? 'Courses will appear here as they are published.' : 'تظهر الدورات هنا بعد نشرها.'}</Empty> : (
        <div className="grid gap-4 md:grid-cols-2 lg:grid-cols-3">
          {courses.map((course) => {
            const display = coursePresentation(course, english);
            const href = `/elrean/catalog/${course.code}${english ? '?lang=en' : ''}`;
            return (
              <Card key={course.code} accent>
                <div className="space-y-3" lang={display.lang} dir={display.direction}>
                  <h2 className="text-lg font-extrabold text-navy"><Link className="hover:underline" href={href}>{display.title}</Link></h2>
                  <p className="line-clamp-3 text-sm text-ink-muted">{display.description}</p>
                  <p className="text-sm font-bold text-gold-700">{coursePrice(course, display.lang === 'en')}</p>
                  <Link className="inline-block text-sm font-bold text-navy underline" href={href}>{display.lang === 'en' ? 'Course details' : 'تفاصيل الدورة'}</Link>
                </div>
              </Card>
            );
          })}
        </div>
      )}
    </div>
  );
}
