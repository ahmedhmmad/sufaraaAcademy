import Image from 'next/image';
import Link from 'next/link';
import type { ReactNode } from 'react';
import { coursePresentation, coursePrice, type CatalogCourse } from '@/lib/learning-catalog';
import { LearningIcon } from './LearningIcon';
import styles from './public-learning.module.css';

export const publicCatalogPath = '/elrean/catalog';
export const learningGoldAction = 'inline-flex min-h-12 w-fit items-center justify-center gap-3 rounded-xl bg-gold px-5 py-2.5 font-extrabold text-navy-900 hover:bg-gold-300';
const shell = 'mx-auto w-full max-w-[1230px] px-5 sm:px-8';

const formats = {
  live: ['لقاءات مباشرة', 'Live sessions'],
  self: ['تعلّم ذاتي', 'Self-paced'],
  mixed: ['تعلّم ذاتي ولقاءات مباشرة', 'Self-paced and live'],
} as const;

const languages = {
  ar: ['العربية', 'Arabic'],
  en: ['الإنجليزية', 'English'],
  both: ['العربية والإنجليزية', 'Arabic and English'],
} as const;

export function localizedLearningHref(path: string, english: boolean) {
  return english ? `${path}?lang=en` : path;
}

export function learningAppHref(path: string) {
  return `${(process.env.PUBLIC_APP_URL ?? '').replace(/\/+$/, '')}${path}`;
}

function AcademyMark({ english }: { english: boolean }) {
  return (
    <Link href={localizedLearningHref('/landing', english)} className="inline-flex items-center gap-3 font-extrabold">
      <Image src="/logo-96.webp" width={46} height={46} alt="" className="h-11 w-11 shrink-0 rounded-full bg-white" />
      <span>
        <span className="block leading-tight">{english ? 'Sufaraa Al-Quran Academy' : 'أكاديمية سفراء القرآن'}</span>
        {!english && <span lang="en" className="hidden text-[0.62rem] font-bold tracking-wider sm:block">SUFARAA AL-QURAN ACADEMY</span>}
      </span>
    </Link>
  );
}

function PublicFrame({ english, languagePath, children }: { english: boolean; languagePath: string; children: ReactNode }) {
  return (
    <div lang={english ? 'en' : 'ar'} dir={english ? 'ltr' : 'rtl'} className="min-h-screen bg-paper text-ink">
      <header className="border-b border-line bg-white text-navy">
        <div className={`${shell} flex flex-wrap items-center justify-between gap-x-5 gap-y-2 py-3 sm:min-h-20`}>
          <AcademyMark english={english} />
          <nav className="flex flex-wrap items-center gap-x-4 gap-y-2 sm:gap-x-7" aria-label={english ? 'Main navigation' : 'التنقل الرئيسي'}>
            <Link className="inline-flex min-h-11 items-center border-b-2 border-gold font-bold" href={localizedLearningHref(publicCatalogPath, english)}>
              {english ? 'Courses' : 'الدورات'}
            </Link>
            <Link className="inline-flex min-h-11 items-center gap-2 font-bold text-ink-muted hover:text-navy" lang={english ? 'ar' : 'en'}
              href={localizedLearningHref(languagePath, !english)}>
              <LearningIcon name="globe" size={17} />{english ? 'العربية' : 'English'}
            </Link>
            <a className="inline-flex min-h-11 items-center rounded-xl border border-line px-4 font-extrabold hover:bg-navy-50" href={learningAppHref('/login')}>
              {english ? 'Sign in' : 'تسجيل الدخول'}
            </a>
          </nav>
        </div>
      </header>
      <main>{children}</main>
      <footer className="bg-navy-900 text-white">
        <div className={`${shell} flex flex-wrap items-center justify-between gap-5 py-9`}>
          <AcademyMark english={english} />
          <a href={learningAppHref('/privacy')} className="font-bold text-navy-50 underline-offset-4 hover:underline">{english ? 'Privacy policy' : 'سياسة الخصوصية'}</a>
        </div>
      </footer>
    </div>
  );
}

function CourseArt({ fatiha }: { fatiha: boolean }) {
  return (
    <div className={styles.courseArt} aria-hidden="true">
      <span className={styles.artRing} />
      <span className={styles.artRingInner} />
      <div className={styles.surahCard} lang="ar" dir="rtl">
        {fatiha ? <><span>بِسْمِ اللَّهِ الرَّحْمَنِ الرَّحِيمِ</span><strong>الفَاتِحَة</strong><small>أُمّ الكِتَاب</small></>
          : <LearningIcon name="book" size={54} />}
      </div>
    </div>
  );
}

export function PublicCourseListing({ courses, english, landing = false, unavailable = false }: {
  courses: CatalogCourse[]; english: boolean; landing?: boolean; unavailable?: boolean;
}) {
  const featured = courses.find((course) => course.code === 'C01') ?? courses[0];
  const otherCourses = courses.filter((course) => course.code !== featured?.code);
  const display = featured && coursePresentation(featured, english);

  return (
    <PublicFrame english={english} languagePath={landing ? '/landing' : publicCatalogPath}>
      <section className={styles.hero}>
        <div className={styles.ornament} aria-hidden="true"><span /><span /><span /></div>
        <div className={`${shell} relative z-10 py-14 sm:py-20 lg:py-24`}>
          <h1 className="max-w-3xl text-4xl font-extrabold leading-[1.18] sm:text-6xl lg:text-7xl">
            {landing
              ? english ? <>Your journey with the Quran<br /><em>starts with one step</em></> : <>رحلتك مع القرآن<br /><em>تبدأ بخطوة</em></>
              : english ? 'Course catalogue' : 'كتالوج الدورات'}
          </h1>
          <p className="mt-5 max-w-xl text-lg leading-relaxed text-navy-50 sm:text-xl">
            {english ? 'Explore Quran learning programmes from Sufaraa Al-Quran Academy.' : 'تعرّف على برامج أكاديمية سفراء القرآن لتعليم التلاوة والتجويد وعلوم القرآن.'}
          </p>
          {landing && <Link className={`${learningGoldAction} mt-8`} href="#courses">{english ? 'Explore courses' : 'استكشف الدورات'} <LearningIcon name="arrow" /></Link>}
        </div>
      </section>
      <section id="courses" aria-labelledby="learning-course-list-title" className={`${shell} scroll-mt-6 py-12 sm:py-20`}>
        <h2 id="learning-course-list-title" className="mb-6 text-3xl font-extrabold text-navy sm:text-4xl">
          {english ? 'Explore our courses' : 'تعلّم بما يناسب مرحلتك'}
        </h2>
        {unavailable && <p className="rounded-2xl border border-line bg-white p-6" role="status">
          {english ? 'Courses are temporarily unavailable. Please try again shortly.' : 'تعذّر عرض الدورات الآن. حاول مرة أخرى بعد قليل.'}
        </p>}
        {!unavailable && !featured && <p className="rounded-2xl border border-line bg-white p-6">
          {english ? 'Courses will appear here as they are published.' : 'تظهر الدورات هنا بعد نشرها.'}
        </p>}
        {featured && display && (
          <article className="grid overflow-hidden rounded-[1.25rem] border border-line bg-white shadow-lift md:grid-cols-[minmax(0,0.9fr)_minmax(0,1.1fr)]">
            <CourseArt fatiha={featured.code === 'C01'} />
            <div lang={display.lang} dir={display.direction} className="flex min-w-0 flex-col justify-center p-6 sm:p-10 lg:p-12">
              <div className="flex flex-wrap items-center gap-3 text-sm font-bold text-ink-muted">
                <span className="rounded-full bg-gold-soft px-3 py-1 text-gold-700">{coursePrice(featured, display.lang === 'en')}</span>
                <span>{formats[featured.mode][display.lang === 'en' ? 1 : 0]}</span>
              </div>
              <h3 className="mt-4 text-2xl font-extrabold text-navy sm:text-4xl">{display.title}</h3>
              <p className="mt-3 line-clamp-4 whitespace-pre-line leading-relaxed text-ink-muted">{display.description}</p>
              <Link href={localizedLearningHref(`${publicCatalogPath}/${featured.code}`, english)} className="mt-6 inline-flex min-h-11 w-fit items-center gap-3 border-t border-line pt-3 font-extrabold text-navy hover:underline">
                {display.lang === 'en' ? 'View course details' : 'عرض تفاصيل الدورة'} <LearningIcon name="arrow" />
              </Link>
            </div>
          </article>
        )}
        {otherCourses.length > 0 && <div className="mt-5 grid gap-4 md:grid-cols-2">
          {otherCourses.map((course) => {
            const item = coursePresentation(course, english);
            return <Link key={course.code} href={localizedLearningHref(`${publicCatalogPath}/${course.code}`, english)} lang={item.lang} dir={item.direction}
              className="flex items-start gap-4 rounded-2xl border border-line bg-white p-5 hover:border-gold sm:items-center">
              <span className="grid h-12 w-12 shrink-0 place-items-center rounded-xl bg-navy-50 text-navy"><LearningIcon name="book" /></span>
              <div className="min-w-0 flex-1">
                <span className="text-sm font-bold text-gold-700">{coursePrice(course, item.lang === 'en')}</span>
                <h3 className="text-xl font-extrabold text-navy">{item.title}</h3>
                <p className="line-clamp-2 text-sm text-ink-muted">{item.description}</p>
              </div>
              <span className="mt-2 shrink-0 text-navy sm:mt-0"><LearningIcon name="arrow" /></span>
            </Link>;
          })}
        </div>}
      </section>
    </PublicFrame>
  );
}

export function PublicCourseDetails({ course, english }: { course: CatalogCourse; english: boolean }) {
  const display = coursePresentation(course, english);
  const i = display.lang === 'en' ? 1 : 0;
  return (
    <PublicFrame english={english} languagePath={`${publicCatalogPath}/${course.code}`}>
      <div className={styles.hero}>
        <div className={`${shell} relative z-10 py-10 sm:py-14`}>
          <Link className="inline-flex min-h-11 items-center gap-2 text-sm font-bold text-navy-50 underline-offset-4 hover:underline"
            href={localizedLearningHref(publicCatalogPath, english)}>{english ? 'All courses' : 'العودة إلى الكتالوج'}</Link>
          <div className="mt-8 grid items-start gap-7 lg:grid-cols-[minmax(0,1fr)_minmax(18rem,0.52fr)] lg:gap-16" dir={display.direction} lang={display.lang}>
            <div>
              <span className="rounded-full bg-gold-soft px-3 py-1 text-sm font-extrabold text-gold-700">{formats[course.mode][i]}</span>
              <h1 className="mt-5 text-4xl font-extrabold leading-tight sm:text-5xl lg:text-6xl">{display.title}</h1>
              <p className="mt-4 max-w-prose whitespace-pre-line text-lg leading-relaxed text-navy-50">{display.description}</p>
            </div>
            <aside className="rounded-2xl bg-white p-6 text-ink shadow-lift sm:p-8">
              <p className="text-sm text-ink-muted">{i ? 'Subscription' : 'الاشتراك'}</p>
              <p className="mt-1 text-3xl font-extrabold text-gold-700">{coursePrice(course, Boolean(i))}</p>
              <dl className="my-5 space-y-3 border-y border-line py-4">
                <div className="flex items-center gap-3"><LearningIcon name="globe" /><dt className="sr-only">{i ? 'Teaching language' : 'لغة التدريس'}</dt><dd>{languages[course.language][i]}</dd></div>
                <div className="flex items-center gap-3"><LearningIcon name="video" /><dt className="sr-only">{i ? 'Format' : 'طريقة التعلّم'}</dt><dd>{formats[course.mode][i]}</dd></div>
              </dl>
              <a href={learningAppHref(`/elrean/apply/${course.code}`)} className={`${learningGoldAction} !w-full`}>
                {i ? 'Apply for this course' : 'طلب الالتحاق بالدورة'} <LearningIcon name="arrow" />
              </a>
            </aside>
          </div>
        </div>
      </div>
      <section className={`${shell} py-12 sm:py-16`} dir={display.direction} lang={display.lang} aria-labelledby="learning-outline-title">
        <h2 id="learning-outline-title" className="mb-5 text-3xl font-extrabold text-navy">{i ? 'What you’ll learn' : 'ماذا ستتعلّم؟'}</h2>
        <p className="max-w-prose whitespace-pre-line rounded-2xl border border-line bg-white p-6 leading-relaxed sm:p-8">{display.outline}</p>
      </section>
    </PublicFrame>
  );
}
