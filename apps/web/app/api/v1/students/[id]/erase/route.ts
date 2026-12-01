import { handleAdminRoute } from '@/lib/server/route-helpers';
import { eraseStudentSpec } from '@/lib/server/specs';

// مسح الطالب نهائياً بطلبه (spec/94): مدير النظام وحده
export async function POST(request: Request, context: { params: Promise<{ id: string }> }) {
  return handleAdminRoute(request, await context.params, eraseStudentSpec);
}
