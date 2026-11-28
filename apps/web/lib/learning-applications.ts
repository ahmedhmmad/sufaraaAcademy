export type ApplicationStatus = 'pending' | 'approved' | 'active' | 'rejected' | 'cancelled';
export const applicationStatus: Record<ApplicationStatus, string> = {
  pending: 'قيد المراجعة', approved: 'مقبول وبانتظار التفعيل', active: 'تم تفعيل الاشتراك',
  rejected: 'مرفوض', cancelled: 'أُلغي الطلب',
};

export type LearningApplication = {
  id: string; code: string; course: string; student: string; status: ApplicationStatus;
  pricing: 'free' | 'monthly'; amount: number | null; currency: string | null; note: string | null; created_at: string;
};

export function applicationFee(application: Pick<LearningApplication, 'pricing' | 'amount' | 'currency'>) {
  return application.pricing === 'free' || application.amount === null || !application.currency
    ? 'مجانية'
    : `${new Intl.NumberFormat('ar', { style: 'currency', currency: application.currency }).format(application.amount)} شهريًا`;
}
