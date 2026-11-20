'use client';

import { Notice } from '@/components/ui';
import { describe } from '@/lib/client-api';

/** سبب الرفض بالعربية من القاموس المشترك (نفس رسائل التطبيق). */
export function Reason({ code, details }: { code: string; details: Record<string, unknown> }) {
  return <Notice kind="error">سبب الرفض: {describe(code, details)}</Notice>;
}
