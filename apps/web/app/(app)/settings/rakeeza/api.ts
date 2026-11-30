// طلبات مسارات التكامل مع الركيزة من المتصفح (D230)، برسالة الخطأ العربية من المسار
import type { Result } from '@/lib/client-api';

export async function api<T>(path: string, method: 'PUT' | 'DELETE' | 'POST', body?: unknown): Promise<Result<T>> {
  const res = await fetch(path, {
    method,
    headers: body ? { 'content-type': 'application/json' } : undefined,
    body: body ? JSON.stringify(body) : undefined,
  }).catch(() => null);
  if (!res) return { ok: false, code: 'internal', message: 'تعذّر الاتصال بالخادم' } as Result<T>;
  const json = (await res.json().catch(() => ({}))) as Record<string, unknown>;
  if (res.ok) return { ok: true, data: json as T };
  return { ok: false, code: String(json.code ?? 'internal'), message: typeof json.message_ar === 'string' ? json.message_ar : `تعذّر التنفيذ (${res.status})` } as Result<T>;
}
