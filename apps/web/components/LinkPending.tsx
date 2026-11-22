'use client';

// إشعار بأن الضغط وصل (D153): غطاء خفيف بمؤشر دوّار على الرابط حتى تفتح الصفحة التالية.
// يوضع داخل <Link> ذي موضع نسبي (relative).
import { useLinkStatus } from 'next/link';

export function LinkPending() {
  const { pending } = useLinkStatus();
  if (!pending) return null;
  return (
    <span role="status" aria-label="جارٍ الفتح" className="absolute inset-0 grid place-items-center rounded-[inherit] bg-white/70">
      <span aria-hidden="true" className="h-7 w-7 animate-spin rounded-full border-[3px] border-gold-200 border-t-gold-700" />
    </span>
  );
}
