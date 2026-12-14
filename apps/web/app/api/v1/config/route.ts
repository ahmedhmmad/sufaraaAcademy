import { NextResponse } from 'next/server';
import { supabaseServerUrl, supabasePublicConfig } from '@/lib/server/config';

// إعداد العميل (ويب وFlutter): عنوان Supabase والحد الأدنى للإصدار. به يصبح الانتقال إلى VPS تغيير إعداد فقط (D1).
export async function GET() {
  const { url, anonKey } = supabasePublicConfig();
  // Keep the previous deployment compatible until the migration is installed.
  let release: Record<string, unknown> = {};
  try {
    const response = await fetch(supabaseServerUrl() + '/rest/v1/rpc/mobile_policy', {
      method: 'POST', headers: { apikey: anonKey, 'Content-Type': 'application/json' }, body: '{}',
      cache: 'no-store', signal: AbortSignal.timeout(2000),
    });
    if (response.ok) release = (await response.json()) ?? {};
  } catch { /* Environment defaults below. */ }
  return NextResponse.json(
    {
      supabase_url: url,
      supabase_anon_key: anonKey,
      api_version: '0.1.0',
      latest_app_version: release.latest_app_version ?? '0.0.0',
      release_notes: release.release_notes ?? '',
      maintenance_message: release.maintenance_message ?? '',
      min_app_version: release.min_app_version ?? process.env.MIN_APP_VERSION ?? '0.0.0',
      offline_max_days: 14,
      handover_public_key: process.env.HANDOVER_PUBLIC_KEY ?? null,
      maintenance: release.maintenance === true || process.env.MAINTENANCE === 'true',
      features: {},
    },
    { headers: { 'Cache-Control': 'no-store' } },
  );
}
