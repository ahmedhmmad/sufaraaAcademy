// غلاف موحد لمسارات Admin API: التوكن، ومفتاح التكرار، والتحقق من الجسم، وتحويل الأخطاء.
import { NextResponse } from 'next/server';
import { z, type ZodType } from 'zod';
import { AppError } from '@/lib/errors';
import { academyDomain } from './config';
import { createAdminClient } from './admin-client';
import { createDeps } from './deps';
import {
  runAdminOperation,
  type AdminDeps,
  type Json,
  type OperationContext,
  type OperationOutcome,
} from './admin-operation';
import type { Services } from './operations';

const uuid = z.string().uuid();

export function readBearerToken(request: Request): string {
  const header = request.headers.get('authorization') ?? '';
  const match = /^Bearer\s+(\S+)$/i.exec(header);
  if (!match?.[1]) throw new AppError('unauthenticated');
  return match[1];
}

export function readIdempotencyKey(request: Request): string {
  const parsed = uuid.safeParse(request.headers.get('idempotency-key'));
  if (!parsed.success) throw new AppError('validation_failed', { fields: ['Idempotency-Key'] });
  return parsed.data;
}

export async function readJsonBody<T>(request: Request, schema: ZodType<T>): Promise<T> {
  let raw: unknown;
  try {
    raw = await request.json();
  } catch {
    throw new AppError('validation_failed', { reason: 'invalid_json' });
  }
  const parsed = schema.safeParse(raw);
  if (!parsed.success) {
    throw new AppError('validation_failed', {
      fields: parsed.error.issues.map((i) => i.path.join('.') || '(root)'),
    });
  }
  return parsed.data;
}

export function errorResponse(error: unknown): NextResponse {
  if (error instanceof AppError) return NextResponse.json(error.toJSON(), { status: error.status });
  console.error('[admin-api] خطأ غير متوقع', error);
  const internal = new AppError('internal');
  return NextResponse.json(internal.toJSON(), { status: internal.status });
}

export interface RouteSpec<B> {
  operation: string;
  bodySchema: ZodType<B>;
  /** مركز النطاق الذي يُفوَّض فيه (أو null) */
  centerId(body: B, params: Record<string, string>): string | null;
  /** الحمولة المربوطة بالتفويض: لا تحوي أسراراً */
  payload(body: B, params: Record<string, string>): Json;
  execute(s: Services, ctx: OperationContext): Promise<OperationOutcome>;
  successStatus?: number;
}

export interface RouteOverrides {
  deps?: AdminDeps;
  services?: Services;
}

export async function handleAdminRoute<B>(
  request: Request,
  params: Record<string, string>,
  spec: RouteSpec<B>,
  overrides: RouteOverrides = {},
): Promise<NextResponse> {
  try {
    const token = readBearerToken(request);
    const idempotencyKey = readIdempotencyKey(request);
    if ('id' in params && !uuid.safeParse(params.id).success) {
      throw new AppError('validation_failed', { fields: ['id'] });
    }
    const body = await readJsonBody(request, spec.bodySchema);

    const admin = overrides.services?.admin ?? createAdminClient();
    const services: Services = overrides.services ?? { admin, academyDomain: academyDomain() };
    const deps = overrides.deps ?? createDeps(admin);

    const result = await runAdminOperation(
      deps,
      {
        token,
        operation: spec.operation,
        centerId: spec.centerId(body, params),
        payload: spec.payload(body, params),
        idempotencyKey,
      },
      (ctx) => spec.execute(services, ctx),
    );

    return NextResponse.json(result.data, {
      status: result.replay ? 200 : (spec.successStatus ?? 200),
      headers: result.replay ? { 'Idempotent-Replay': 'true' } : undefined,
    });
  } catch (error) {
    return errorResponse(error);
  }
}
