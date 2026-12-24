'use client';

import { useEffect, useRef, type ReactNode } from 'react';

/** نموذج تصفية GET يُطبَّق فور تغيير أي قائمة أو شهر، فلا تبقى أعداد التصفية السابقة ظاهرة مع اختيار جديد (تعديل D284) */
export function AutoSubmitForm({ action, className, children }: { action: string; className?: string; children: ReactNode }) {
  const form = useRef<HTMLFormElement>(null);
  useEffect(() => {
    const el = form.current;
    if (!el) return;
    const submit = () => el.requestSubmit();
    el.addEventListener('change', submit);
    // منتقي الشهر زر وحقل مخفي: لا يُطلق change، فيُعلن اختياره بهذا الحدث بعد تحديث الحقل
    el.addEventListener('month-select', submit);
    return () => {
      el.removeEventListener('change', submit);
      el.removeEventListener('month-select', submit);
    };
  }, []);
  return (
    <form ref={form} method="get" action={action} className={className}>
      {children}
    </form>
  );
}
