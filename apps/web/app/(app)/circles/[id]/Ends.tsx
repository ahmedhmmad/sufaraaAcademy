'use client';

import { ConfirmButton } from '@/components/ConfirmButton';
import { rpc } from '@/lib/client-api';

export function EndTeacher({ circleId, userId }: { circleId: string; userId: string }) {
  return <ConfirmButton label="إنهاء التكليف" action={() => rpc('end_circle_teacher', { p_circle: circleId, p_user: userId })} />;
}

export function EndEnrollment({ enrollmentId, version }: { enrollmentId: string; version: number }) {
  return (
    <ConfirmButton
      label="إنهاء التسجيل"
      action={() => rpc('end_enrollment', { p_enrollment: enrollmentId, p_status: 'ended', p_expected_version: version })}
    />
  );
}
