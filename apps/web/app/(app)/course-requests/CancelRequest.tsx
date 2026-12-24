'use client';

import { ConfirmButton } from '@/components/ConfirmButton';
import { rpc } from '@/lib/client-api';

/** spec/125: إلغاء الطلب من القائمة دون فتح صفحته */
export function CancelRequest({ requestId }: { requestId: string }) {
  return <ConfirmButton label="إلغاء الطلب" confirmLabel="تأكيد الإلغاء" action={() => rpc('cancel_course_request', { p_id: requestId })} />;
}
