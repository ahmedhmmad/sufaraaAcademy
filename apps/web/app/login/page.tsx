import { AuthShell } from '@/components/AuthShell';
import { appDownload } from '@/lib/server/app-download';
import { LoginForm } from './LoginForm';
import { loginDestination } from '@/lib/login-destination';

// يُقرأ الملف المنشور عند كل طلب: نشر إصدار جديد من التطبيق لا يحتاج إعادة بناء الويب (D172)
export const dynamic = 'force-dynamic';

export default async function LoginPage({ searchParams }: { searchParams: Promise<{ continue?: string }> }) {
  const app = appDownload();
  const next = (await searchParams).continue;
  const target = loginDestination(next);
  return (
    <AuthShell title="تسجيل الدخول" subtitle="أكاديمية سفراء القرآن">
      <LoginForm target={target} />
      {app ? (
        <div className="mt-6 border-t border-line pt-5 text-center">
          <a
            href="/api/v1/app/download"
            download
            className="inline-flex w-full items-center justify-center gap-2 rounded-xl border border-navy px-4 py-2.5 text-sm font-bold text-navy transition hover:bg-navy-50"
          >
            <svg aria-hidden="true" viewBox="0 0 24 24" className="h-5 w-5" fill="none" stroke="currentColor" strokeWidth={2} strokeLinecap="round" strokeLinejoin="round">
              <path d="M12 3v12m0 0 4-4m-4 4-4-4M5 21h14" />
            </svg>
            تنزيل تطبيق المعلم (أندرويد)
          </a>
          <p className="mt-2 text-xs text-ink-muted">
            {app.version ? `الإصدار ${app.version} · ` : ''}
            {(app.size / (1024 * 1024)).toFixed(0)} م.ب · لهواتف أندرويد الحديثة (64 بت)
          </p>
        </div>
      ) : null}
      {/* D177: سياسة الخصوصية وحذف الحساب (عامة) */}
      <p className="mt-5 text-center text-xs">
        <a href="/privacy" className="font-bold text-ink-muted hover:text-navy hover:underline">سياسة الخصوصية وحذف الحساب</a>
      </p>
    </AuthShell>
  );
}
