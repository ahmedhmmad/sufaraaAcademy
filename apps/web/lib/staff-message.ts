// رسالة واتساب للطاقم في مسار الاختبار والشهادات (spec/121): ما حدث، والمطلوب، ورابط صفحته. تُجمع خطوات الشخص في رسالة واحدة.
import { withHonorific } from './honorific';
import { siteBase } from './letter-message';

export interface StaffWaItem {
  kind: string;
  title: string;
  link: string | null;
  center: string | null;
  exam_kind: string | null;
  total: number;
  passed: number;
  certificates: number;
}
export interface StaffWaMessage {
  id: string;
  phone: string;
  name: string;
  honorific: string | null;
  items: StaffWaItem[];
}

function block(i: StaffWaItem, base: string): string {
  const where = `«${i.title}»${i.center ? ` في ${i.center}` : ''}`;
  const results = i.total ? `عدد الناجحين: ${i.passed} من ${i.total}` : null;
  const certs = `عدد الشهادات: ${i.certificates}`;
  const [what, count, todo] = ((): [string, string | null, string] => {
    switch (i.kind) {
      case 'exam_scored':
        return [`انتهى رصد نتائج ${where}، وهي بانتظار اعتمادك.`, results, 'يُرجى الدخول إلى الموقع ومراجعة النتائج واعتمادها:'];
      case 'program_cert_center':
        return [`وصل كشف نتائج ${where}، وهو بانتظار اعتمادك.`, results, 'يُرجى الدخول إلى الموقع ومراجعة الكشف واعتماده:'];
      case 'exam_department':
        return [`اعتمد مشرف المركز نتائج ${where}، وهي بانتظار اعتمادك.`, results, 'يُرجى الدخول إلى الموقع ومراجعة النتائج واعتمادها:'];
      case 'exam_returned':
        return [`أُعيد إليك ${where}.`, results, 'السبب والمعالجة في الموقع:'];
      case 'exam_approved':
        return [`اعتُمدت نتائج ${where}.`, results, 'للعلم والمتابعة:'];
      case 'certificate_pending':
        return [`شهادات ${where} بانتظار موافقتك.`, certs, 'يُرجى الدخول إلى الموقع ومراجعتها والموافقة عليها:'];
      case 'certificates_issued':
        return [`صدرت شهادات ${where}.`, certs, 'للاطلاع عليها:'];
      case 'certificate_rejected':
        return [`رفضت الإدارة شهادات من ${where}.`, certs, 'السبب والمعالجة في الموقع:'];
      // spec/125: العنوان هنا نص الإشعار نفسه
      case 'approval_pending':
        return [`بانتظار اعتمادك: ${i.title}`, null, 'يُرجى الدخول إلى الموقع ومراجعة الطلب:'];
      case 'course_request_approved':
        return [`اعتُمدت دورة جديدة: ${i.title}`, null, 'للعلم والمتابعة:'];
      // spec/141: العنوان نص التذكير باسم الحلقة وشهرها
      case 'monthly_report_reminder':
        return [`تذكير: ${i.title}`, null, 'يُرجى الدخول إلى الموقع ومراجعته:'];
      default:
        return [where, null, 'التفاصيل في الموقع:'];
    }
  })();
  return [what, count, todo, `${base}${i.link ?? '/notifications'}`].filter(Boolean).join('\n');
}

export function staffWaText(m: StaffWaMessage, base = siteBase()): string {
  const b = base.replace(/\/+$/, '');
  return `السلام عليكم ورحمة الله ${withHonorific(m.name, m.honorific)}،\n${m.items.map((i) => block(i, b)).join('\n\n')}`;
}
