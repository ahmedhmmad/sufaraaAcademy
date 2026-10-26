'use client';

import { ConfirmButton } from '@/components/ConfirmButton';
import { rpc } from '@/lib/client-api';

export function MembershipEnd({ userId, centerId, role }: { userId: string; centerId: string; role: string }) {
  return (
    <ConfirmButton
      label="إنهاء العضوية"
      action={() => rpc('set_center_membership', { p_user: userId, p_center: centerId, p_role: role, p_active: false })}
    />
  );
}
