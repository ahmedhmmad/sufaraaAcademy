import { headers } from 'next/headers';
import { redirect } from 'next/navigation';

/**
 * الدورة تُفتح من /courses/<id> والحلقة من /circles/<id> (D109): الصفحة واحدة والعنوان يتبع النوع.
 * الوسيط يمرر العنوان الأصلي في ترويستين، فإن فُتح النوع من عنوان الآخر حُوِّل (الروابط القديمة تعمل) مع الحفاظ على المسار الفرعي والاستعلام.
 */
export async function enforceCircleRoute(type: string): Promise<void> {
  const h = await headers();
  const path = h.get('x-req-path') ?? '';
  const search = h.get('x-req-search') ?? '';
  const wantCourse = type === 'course';
  if (!path) return;
  const onCourseUrl = path.startsWith('/courses/');
  const onCircleUrl = path.startsWith('/circles/');
  if (wantCourse && onCircleUrl) redirect(path.replace(/^\/circles\//, '/courses/') + search);
  if (!wantCourse && onCourseUrl) redirect(path.replace(/^\/courses\//, '/circles/') + search);
}
