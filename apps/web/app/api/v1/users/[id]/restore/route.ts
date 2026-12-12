import { handleAdminRoute } from '@/lib/server/route-helpers';
import { restoreUserSpec } from '@/lib/server/specs';

export async function POST(request: Request, context: { params: Promise<{ id: string }> }) {
  return handleAdminRoute(request, await context.params, restoreUserSpec);
}
