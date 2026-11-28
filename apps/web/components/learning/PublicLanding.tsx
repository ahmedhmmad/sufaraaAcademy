import Image from 'next/image';
import Link from 'next/link';
import type { ReactNode } from 'react';
import { coursePresentation, coursePrice, type CatalogCourse } from '@/lib/learning-catalog';
import { LandingHeader } from './LandingHeader';
import { LearningIcon } from './LearningIcon';
import { formats, languages, learningAppHref, localizedLearningHref, publicCatalogPath } from './PublicLearning';
import styles from './public-landing.module.css';

const copy = {
  ar: {
    dir: "rtl" as const,
    skip: "انتقل إلى المحتوى",
    academy: "أكاديمية سفراء القرآن",
    academyShort: "سفراء القرآن",
    nav: [
      ["عن الأكاديمية", "#about"],
      ["الدورات", "#courses"],
      ["كيف تلتحق؟", "#steps"],
      ["الأسئلة الشائعة", "#faq"],
    ],
    menu: "القائمة",
    login: "تسجيل الدخول",
    language: "English",
    eyebrow: "تعليم قرآني بمنهج واضح",
    heroTitle: "رحلتك مع القرآن تبدأ بخطوة",
    heroBody:
      "تعرّف على دورات أكاديمية سفراء القرآن في التلاوة والتجويد وعلوم القرآن، واختر ما يناسبك.",
    explore: "استكشف الدورات",
    how: "كيف تلتحق؟",
    verseTitle: "اقْرَأْ وَرَتِّلْ",
    verseBody: "مسار تعلّم هادئ، يبدأ من مستواك ويتقدّم بك خطوةً بعد خطوة.",
    aboutKicker: "عن الأكاديمية",
    aboutTitle: "تعلّم القرآن بوضوح، وامضِ في مسارك بثقة",
    aboutIntro:
      "تقدّم أكاديمية سفراء القرآن تعليمًا متخصصًا في تلاوة القرآن الكريم وتجويده وعلومه، عبر دورات مصمّمة لمستويات واحتياجات مختلفة.",
    learnTitle: "ماذا ستتعلّم؟",
    learnBody: "تعرّف في صفحة كل دورة على أهدافها، ومحاورها، والمتطلبات السابقة للالتحاق بها.",
    methodTitle: "كيف ستتعلّم؟",
    methodBody:
      "تختلف طريقة التعلّم حسب الدورة؛ فقد تكون لقاءات مباشرة، أو تعلّمًا ذاتيًا، أو مزيجًا منهما.",
    coursesKicker: "الدورات المتاحة",
    coursesTitle: "اختر الدورة الأنسب لرحلتك",
    coursesBody: "اطّلع على تفاصيل كل دورة لمعرفة محتواها وطريقة التعلّم بها قبل تقديم طلب الالتحاق.",
    allCourses: "جميع الدورات",
    featured: "دورة بارزة",
    method: "طريقة التعلّم",
    teachingLanguage: "لغة التدريس",
    price: "السعر",
    details: "عرض تفاصيل الدورة",
    emptyTitle: "لا توجد دورات منشورة حاليًا",
    emptyBody: "ستظهر الدورات الجديدة هنا فور نشرها.",
    errorTitle: "تعذّر عرض الدورات مؤقتًا",
    errorBody: "يرجى المحاولة مرة أخرى بعد قليل.",
    stepsKicker: "كيف تلتحق؟",
    stepsTitle: "ثلاث خطوات تفصلك عن بداية الرحلة",
    steps: [
      ["اختر دورة", "تصفّح الدورات المنشورة واختر ما يناسب هدفك ومستواك."],
      ["راجع تفاصيلها", "اقرأ المحتوى وطريقة التعلّم والمتطلبات بعناية."],
      ["قدّم طلب الالتحاق", "سجّل الدخول، ثم أكمل طلبك من صفحة الدورة."],
    ],
    accountNote: "يتطلب تقديم الطلب حسابًا مرتبطًا بملف طالب نشط.",
    browse: "تصفّح الدورات",
    faqKicker: "الأسئلة الشائعة",
    faqTitle: "إجابات تساعدك قبل البدء",
    faqs: [
      [
        "ما طريقة التعلّم في الدورات؟",
        "تختلف حسب الدورة؛ فقد تكون مباشرة أو ذاتية أو مزيجًا منهما. ستجد الطريقة المحددة في صفحة تفاصيل الدورة.",
      ],
      [
        "ما لغة التدريس؟",
        "تُعرض لغة التدريس في تفاصيل كل دورة عند توفرها، لأنها قد تختلف من دورة لأخرى.",
      ],
      ["أين أجد سعر الدورة؟", "يظهر السعر في صفحة تفاصيل الدورة عند توفره."],
      [
        "كيف أقدّم طلب الالتحاق؟",
        "اختر الدورة، وراجع تفاصيلها، ثم سجّل الدخول وقدّم الطلب من صفحة الدورة.",
      ],
    ],
    footerBody: "رحلة متأنية لتعلّم كتاب الله، بخطوات واضحة ومسارات تناسبك.",
    privacy: "سياسة الخصوصية",
    rights: "أكاديمية سفراء القرآن. جميع الحقوق محفوظة.",
  },
  en: {
    dir: "ltr" as const,
    skip: "Skip to content",
    academy: "Sufaraa Al-Quran Academy",
    academyShort: "Sufaraa Al-Quran",
    nav: [
      ["About the academy", "#about"],
      ["Courses", "#courses"],
      ["How to join", "#steps"],
      ["FAQs", "#faq"],
    ],
    menu: "Menu",
    login: "Log in",
    language: "العربية",
    eyebrow: "Quran learning with a clear path",
    heroTitle: "Your journey with the Quran begins with one step",
    heroBody:
      "Explore Sufaraa Al-Quran Academy courses in recitation, Tajweed, and Quranic studies, and choose what suits you.",
    explore: "Explore courses",
    how: "How to join",
    verseTitle: "READ & RECITE",
    verseBody:
      "A calm learning path that meets you at your level and moves forward one step at a time.",
    aboutKicker: "About the academy",
    aboutTitle: "Learn the Quran with clarity, and follow your path with confidence",
    aboutIntro:
      "Sufaraa Al-Quran Academy provides focused learning in Quran recitation, Tajweed, and Quranic studies through courses designed for different levels and needs.",
    learnTitle: "What will you learn?",
    learnBody:
      "Each course page explains its objectives, topics, and any prerequisites for joining.",
    methodTitle: "How will you learn?",
    methodBody:
      "The format varies by course: live sessions, self-paced learning, or a blend of both.",
    coursesKicker: "Available courses",
    coursesTitle: "Choose the right course for your journey",
    coursesBody:
      "Review each course before applying to understand its content and learning format.",
    allCourses: "View all courses",
    featured: "Featured course",
    method: "Learning format",
    teachingLanguage: "Teaching language",
    price: "Price",
    details: "View course details",
    emptyTitle: "No courses are published right now",
    emptyBody: "New courses will appear here once published.",
    errorTitle: "Courses are temporarily unavailable",
    errorBody: "Please try again in a little while.",
    stepsKicker: "How to join",
    stepsTitle: "Three steps to begin your journey",
    steps: [
      [
        "Choose a course",
        "Browse published courses and choose one that fits your goals and level.",
      ],
      ["Review the details", "Read the content, learning format, and requirements carefully."],
      ["Submit your application", "Log in, then complete your application from the course page."],
    ],
    accountNote: "Applying requires an account linked to an active student profile.",
    browse: "Browse courses",
    faqKicker: "Frequently asked questions",
    faqTitle: "Answers to help you get started",
    faqs: [
      [
        "How are the courses delivered?",
        "It varies by course: live, self-paced, or blended. The exact format is listed on each course page.",
      ],
      [
        "What language are courses taught in?",
        "The teaching language is shown in the course details when available, as it may vary by course.",
      ],
      [
        "Where can I find the course price?",
        "The price appears on the course details page when available.",
      ],
      [
        "How do I apply?",
        "Choose a course, review its details, then log in and apply from the course page.",
      ],
    ],
    footerBody:
      "A thoughtful journey to learn the Book of Allah, through clear steps and paths that suit you.",
    privacy: "Privacy policy",
    rights: "Sufaraa Al-Quran Academy. All rights reserved.",
  },
} as const;

function ArrowIcon({ className = "" }: { className?: string }) {
  return (
    <svg className={className} viewBox="0 0 24 24" fill="none" aria-hidden="true">
      <path
        d="M5 12h14M13 6l6 6-6 6"
        stroke="currentColor"
        strokeWidth="1.8"
        strokeLinecap="round"
        strokeLinejoin="round"
      />
    </svg>
  );
}

function BrandMark() {
  return (
    <span className={styles.brandMark} aria-hidden="true">
      <Image src="/logo-224.webp" width={88} height={88} alt="" />
    </span>
  );
}

function SectionHeading({
  kicker,
  title,
  body,
  action,
}: {
  kicker: string;
  title: string;
  body?: string;
  action?: ReactNode;
}) {
  return (
    <div className={styles.sectionHeading}>
      <div>
        <p className={styles.kicker}>{kicker}</p>
        <h2>{title}</h2>
        {body && <p className={styles.sectionIntro}>{body}</p>}
      </div>
      {action}
    </div>
  );
}

function CourseCard({ course, english, featured = false }: {
  course: CatalogCourse;
  english: boolean;
  featured?: boolean;
}) {
  const display = coursePresentation(course, english);
  const t = copy[display.lang];
  const languageIndex = display.lang === 'en' ? 1 : 0;
  const fatiha = course.code === 'C01';

  return (
    <article className={featured ? styles.courseCard : styles.compactCourse}>
      {featured && (
        <div className={styles.courseArt} aria-hidden="true">
          <div className={styles.courseRosette}>
            {fatiha ? <span>١</span> : <LearningIcon name="book" size={42} />}
          </div>
          {fatiha && (
            <>
              <span className={styles.courseArtLine} />
              <span className={styles.courseArtLabel} lang="ar" dir="rtl">الفاتحة</span>
            </>
          )}
        </div>
      )}
      <div className={styles.courseContent} lang={display.lang} dir={display.direction}>
        {featured && <span className={styles.tag}>{t.featured}</span>}
        <h3>{display.title}</h3>
        <p>{display.description}</p>
        <dl className={styles.courseMeta}>
          <div><dt>{t.method}</dt><dd>{formats[course.mode][languageIndex]}</dd></div>
          <div><dt>{t.teachingLanguage}</dt><dd>{languages[course.language][languageIndex]}</dd></div>
          {(course.pricing === 'free' || (course.amount !== null && course.currency)) && (
            <div><dt>{t.price}</dt><dd>{coursePrice(course, Boolean(languageIndex))}</dd></div>
          )}
        </dl>
        <Link className={styles.textLink} href={localizedLearningHref(`${publicCatalogPath}/${course.code}`, english)}>
          {t.details}
          <ArrowIcon className={styles.arrow} />
        </Link>
      </div>
    </article>
  );
}

function FaqItem({ question, answer }: { question: string; answer: string }) {
  return (
    <details className={styles.faqItem}>
      <summary>
        <span>{question}</span>
        <span className={styles.faqPlus} aria-hidden="true" />
      </summary>
      <p>{answer}</p>
    </details>
  );
}

export function PublicLanding({ courses, english, unavailable }: {
  courses: CatalogCourse[];
  english: boolean;
  unavailable: boolean;
}) {
  const language = english ? 'en' : 'ar';
  const targetLanguage = english ? 'ar' : 'en';
  const t = copy[language];
  const featured = courses.find((course) => course.code === 'C01') ?? courses[0];
  const otherCourses = courses.filter((course) => course.code !== featured?.code);
  const homeHref = localizedLearningHref('/landing', english);
  const languageHref = localizedLearningHref('/landing', !english);
  const catalogHref = localizedLearningHref(publicCatalogPath, english);
  const loginHref = learningAppHref('/login');

  return (
    <div className={styles.siteShell} lang={language} dir={t.dir}>
      <a className={styles.skipLink} href="#main">{t.skip}</a>
      <LandingHeader
        brand={<Link className={styles.brand} href={homeHref} aria-label={t.academy}>
          <BrandMark />
          <span className={styles.brandName}>{t.academyShort}</span>
        </Link>}
        navigation={t.nav}
        menuLabel={t.menu}
        loginLabel={t.login}
        loginHref={loginHref}
        languageLabel={t.language}
        languageHref={languageHref}
        targetLanguage={targetLanguage}
      />
      <main id="main" tabIndex={-1}>
        <section className={styles.hero}>
          <div className={styles.heroPattern} aria-hidden="true" />
          <div className={styles.container + ' ' + styles.heroGrid}>
            <div className={styles.heroCopy}>
              <p className={styles.eyebrow}>
                <span />
                {t.eyebrow}
              </p>
              <h1>{t.heroTitle}</h1>
              <p className={styles.heroBody}>{t.heroBody}</p>
              <div className={styles.heroActions}>
                <a className={styles.primaryButton} href="#courses">
                  {t.explore}
                  <ArrowIcon className={styles.arrow} />
                </a>
                <a className={styles.secondaryLink} href="#steps">
                  {t.how}
                  <ArrowIcon className={styles.arrow} />
                </a>
              </div>
            </div>

            <div className={styles.heroVisual}>
              <span className={styles.visualOrbit + ' ' + styles.orbitOne} />
              <span className={styles.visualOrbit + ' ' + styles.orbitTwo} />
              <div className={styles.visualCard}>
                <span className={styles.corner + ' ' + styles.cornerA} />
                <span className={styles.corner + ' ' + styles.cornerB} />
                <div className={styles.visualMedallion}>
                  <svg viewBox="0 0 130 130" aria-hidden="true">
                    <path
                      d="M65 9 80 24l21-2 3 21 17 12-12 18 6 20-20 7-9 20-21-9-21 9-9-20-20-7 6-20L9 55l17-12 3-21 21 2L65 9Z"
                      fill="none"
                      stroke="currentColor"
                      strokeWidth="1.2"
                    />
                    <circle
                      cx="65"
                      cy="65"
                      r="43"
                      fill="none"
                      stroke="currentColor"
                      strokeWidth="1"
                    />
                  </svg>
                  <strong aria-hidden="true">{language === "ar" ? "اقرأ" : "READ"}</strong>
                </div>
                <p>{t.verseTitle}</p>
                <span className={styles.visualDivider}>
                  <i />
                </span>
                <small>{t.verseBody}</small>
              </div>
            </div>
          </div>
          <div className={styles.heroBottomMark} aria-hidden="true">
            ✦
          </div>
        </section>

        <section className={styles.aboutSection} id="about">
          <div className={styles.container}>
            <SectionHeading kicker={t.aboutKicker} title={t.aboutTitle} />
            <div className={styles.aboutGrid}>
              <p className={styles.aboutLead}>{t.aboutIntro}</p>
              <div className={styles.learningCards}>
                <article>
                  <span className={styles.aboutIcon}><LearningIcon name="book" /></span>
                  <div>
                    <h3>{t.learnTitle}</h3>
                    <p>{t.learnBody}</p>
                  </div>
                </article>
                <article>
                  <span className={styles.aboutIcon}><LearningIcon name="settings" /></span>
                  <div>
                    <h3>{t.methodTitle}</h3>
                    <p>{t.methodBody}</p>
                  </div>
                </article>
              </div>
            </div>
          </div>
        </section>

        <section className={styles.coursesSection} id="courses">
          <div className={styles.container}>
            <SectionHeading
              kicker={t.coursesKicker}
              title={t.coursesTitle}
              body={t.coursesBody}
              action={
                <Link className={styles.outlineButton} href={catalogHref}>
                  {t.allCourses}
                  <ArrowIcon className={styles.arrow} />
                </Link>
              }
            />
            {featured ? (
              <>
                <CourseCard course={featured} english={english} featured />
                {otherCourses.length > 0 && (
                  <div className={styles.courseGrid}>
                    {otherCourses.map((course) => <CourseCard key={course.code} course={course} english={english} />)}
                  </div>
                )}
              </>
            ) : (
              <div className={styles.courseStatus} role={unavailable ? 'status' : undefined}>
                <h3>{unavailable ? t.errorTitle : t.emptyTitle}</h3>
                <p>{unavailable ? t.errorBody : t.emptyBody}</p>
              </div>
            )}
          </div>
        </section>

        <section className={styles.stepsSection} id="steps">
          <div className={styles.container}>
            <SectionHeading kicker={t.stepsKicker} title={t.stepsTitle} />
            <div className={styles.stepsGrid}>
              {t.steps.map(([title, body], index) => (
                <article className={styles.stepCard} key={title}>
                  <div className={styles.stepTop}>
                    <span>0{index + 1}</span>
                    {index < 2 && <ArrowIcon className={styles.stepArrow} />}
                  </div>
                  <h3>{title}</h3>
                  <p>{body}</p>
                </article>
              ))}
            </div>
            <div className={styles.accountNote}>
              <span aria-hidden="true">i</span>
              <p>{t.accountNote}</p>
              <a href={catalogHref}>
                {t.browse}
                <ArrowIcon className={styles.arrow} />
              </a>
            </div>
          </div>
        </section>

        <section className={styles.faqSection} id="faq">
          <div className={styles.container + ' ' + styles.faqLayout}>
            <div className={styles.faqTitle}>
              <p className={styles.kicker}>{t.faqKicker}</p>
              <h2>{t.faqTitle}</h2>
              <div className={styles.faqOrnament} aria-hidden="true">
                <span />
                <BrandMark />
              </div>
            </div>
            <div className={styles.faqList}>
              {t.faqs.map(([question, answer]) => (
                <FaqItem key={question} question={question} answer={answer} />
              ))}
            </div>
          </div>
        </section>
      </main>

      <footer className={styles.footer}>
        <div className={styles.container + ' ' + styles.footerMain}>
          <div className={styles.footerBrand}>
            <Link className={styles.brand} href={homeHref} aria-label={t.academy}>
              <BrandMark />
              <span className={styles.brandName}>{t.academyShort}</span>
            </Link>
            <p>{t.footerBody}</p>
          </div>
          <nav aria-label={t.menu}>
            <a href="#about">{t.nav[0][0]}</a>
            <a href={catalogHref}>{t.nav[1][0]}</a>
            <a href="#steps">{t.nav[2][0]}</a>
          </nav>
          <nav aria-label={t.login}>
            <a href={loginHref}>{t.login}</a>
            <a href={learningAppHref('/privacy')}>{t.privacy}</a>
            <a href="#faq">{t.nav[3][0]}</a>
          </nav>
        </div>
        <div className={styles.container + ' ' + styles.footerBottom}>
          <p>
            © {new Date().getFullYear()} {t.rights}
          </p>
          <Link className={styles.footerLanguage} href={languageHref} hrefLang={targetLanguage} lang={targetLanguage}>{t.language}</Link>
        </div>
      </footer>
    </div>
  );
}
