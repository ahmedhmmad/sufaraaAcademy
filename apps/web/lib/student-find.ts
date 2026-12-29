// نتيجة البحث برقم الهوية (teacher_find_student: D186، D296، D300)
export interface OtherCenterStudent { id: string; full_name: string; center: string }
export type FindResult =
  | { found: true; student: { id: string; full_name: string; gender: string | null; last_circle: string | null; ended_on: string | null; current_circle?: string | null } }
  | {
      found: false;
      reason?: 'already_in_circle' | 'student_inactive' | 'join_request_pending' | 'transfer_request_pending' | 'other_center' | 'other_center_transfer';
      /** الدورة: طلب ضم، ويبقى في مركزه */
      student?: OtherCenterStudent;
      /** حلقة التحفيظ: طلب نقل إلى المركز */
      transfer?: OtherCenterStudent;
    };

export const FIND_REASON: Record<string, string> = {
  already_in_circle: 'الطالب مسجَّل هنا من قبل.',
  student_inactive: 'حساب الطالب موقوف: راجع مشرف المركز.',
  join_request_pending: 'أُرسل طلب ضمه من قبل، وينتظر الموافقة.',
  transfer_request_pending: 'للطالب طلب نقل قائم ينتظر الموافقة.',
};
