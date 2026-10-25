'use client';

import { useSyncExternalStore } from 'react';

const subscribe = () => () => {};

/**
 * false على الخادم وأثناء التحميل الأول، ثم true بعد اكتمال التفاعل.
 * تُعطَّل به أزرار الإرسال: قبل اكتمال التحميل لا يوجد معالج onSubmit، فيرسل المتصفح النموذج
 * نصياً وتظهر كلمة المرور في عنوان الصفحة. (تعطيل زر الإرسال الافتراضي يمنع حتى Enter.)
 */
export function useHydrated(): boolean {
  return useSyncExternalStore(subscribe, () => true, () => false);
}
