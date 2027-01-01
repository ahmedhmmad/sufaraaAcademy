import { AuthShell } from '@/components/AuthShell';
import { PLAY_STORE_URL } from '@/lib/app-store';
import { LoginForm } from './LoginForm';
import { loginDestination } from '@/lib/login-destination';

export default async function LoginPage({ searchParams }: { searchParams: Promise<{ continue?: string }> }) {
  const next = (await searchParams).continue;
  const target = loginDestination(next);
  return (
    <AuthShell title="تسجيل الدخول" subtitle="أكاديمية سفراء القرآن">
      <LoginForm target={target} />
      <div className="mt-4 flex flex-wrap items-center justify-center gap-2.5 border-t border-line pt-4">
        {/* شارة Google الرسمية كما هي (D309)، والهامش السالب يلغي الفراغ الشفاف حولها. اسم الملف يبدأ بـlogo ليمرّ من الوسيط بلا دخول. */}
        <a href={PLAY_STORE_URL} target="_blank" rel="noopener noreferrer" className="block h-10 w-[134px] overflow-hidden rounded-md">
          {/* eslint-disable-next-line @next/next/no-img-element */}
          <img src="/logo-google-play-ar.png" alt="تطبيق المعلم: احصل عليه من Google Play" width={646} height={250} className="-m-2.5 h-auto w-[154px] max-w-none" />
        </a>
        <p className="flex h-10 w-[134px] items-center justify-center gap-2 rounded-md border border-line bg-navy-50 text-ink-muted">
          <svg aria-hidden="true" viewBox="0 0 384 512" className="h-5 w-5" fill="currentColor">
            <path d="M318.7 268.7c-.2-36.7 16.4-64.4 50-84.8-18.8-26.9-47.2-41.7-84.7-44.6-35.5-2.8-74.3 20.7-88.5 20.7-15 0-49.4-19.7-76.4-19.7C63.3 141.2 4 184.8 4 273.5q0 39.3 14.4 81.2c12.8 36.7 59 126.7 107.2 125.2 25.2-.6 43-17.9 75.8-17.9 31.8 0 48.3 17.9 76.4 17.9 48.6-.7 90.4-82.5 102.6-119.3-65.2-30.7-61.7-90-61.7-91.9zm-56.6-164.2c27.3-32.4 24.8-61.9 24-72.5-24.1 1.4-52 16.4-67.9 34.9-17.5 19.8-27.8 44.3-25.6 71.9 26.1 2 49.9-11.4 69.5-34.3z" />
          </svg>
          <span className="text-right leading-tight"><b className="block text-xs text-navy">قريباً على</b><bdi className="block text-sm font-bold">App Store</bdi></span>
        </p>
      </div>
      {/* D177: سياسة الخصوصية وحذف الحساب (عامة) */}
      <p className="mt-3 text-center text-xs">
        <a href="/privacy" className="font-bold text-ink-muted hover:text-navy hover:underline">سياسة الخصوصية وحذف الحساب</a>
      </p>
    </AuthShell>
  );
}
