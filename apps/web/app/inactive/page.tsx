import { SignOutButton } from '@/components/SignOutButton';

// حساب في Auth بلا ملف نشط في النظام: صفحة منفصلة لتجنب حلقة إعادة توجيه
export default function InactivePage() {
  return (
    <main className="flex min-h-screen flex-col items-center justify-center gap-4 px-4 text-center">
      <h1 className="text-xl font-bold text-navy">حسابك غير مفعّل</h1>
      <p className="max-w-md text-ink-muted">تواصل مع مشرف مركزك أو إدارة الأكاديمية لتفعيل الحساب.</p>
      <SignOutButton className="rounded-lg border border-navy px-4 py-2 text-navy hover:bg-gold-soft" />
    </main>
  );
}
