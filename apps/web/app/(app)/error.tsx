'use client';

import { btnPrimary, Notice } from '@/components/ui';

export default function AppError({ error, reset }: { error: Error & { digest?: string }; reset: () => void }) {
  return (
    <div className="space-y-3">
      <Notice kind="error">تعذّر تحميل الصفحة. إن تكرر الأمر فأبلغ الإدارة{error.digest ? ` (المرجع: ${error.digest})` : ''}.</Notice>
      <button type="button" className={btnPrimary} onClick={reset}>
        إعادة المحاولة
      </button>
    </div>
  );
}
