import { handleAdminRoute } from '@/lib/server/route-helpers';
import { createUserSpec } from '@/lib/server/specs';

export async function POST(request: Request) {
  return handleAdminRoute(request, {}, createUserSpec);
}
