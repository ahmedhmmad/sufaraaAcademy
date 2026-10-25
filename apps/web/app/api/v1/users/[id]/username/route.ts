import { handleAdminRoute } from '@/lib/server/route-helpers';
import { changeUsernameSpec } from '@/lib/server/specs';

export async function POST(request: Request, context: { params: Promise<{ id: string }> }) {
  return handleAdminRoute(request, await context.params, changeUsernameSpec);
}
