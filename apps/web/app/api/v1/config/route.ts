import { NextResponse } from 'next/server';
import { supabasePublicConfig } from '@/lib/server/config';

// إعداد العميل (ويب وFlutter): عنوان Supabase والحد الأدنى للإصدار. به يصبح الانتقال إلى VPS تغيير إعداد فقط (D1).
export function GET() {
  const { url, anonKey } = supabasePublicConfig();
  return NextResponse.json(
    {
      supabase_url: url,
      supabase_anon_key: anonKey,
      api_version: '0.1.0',
      min_app_version: process.env.MIN_APP_VERSION ?? '0.0.0',
      offline_max_days: 14,
      handover_public_key: process.env.HANDOVER_PUBLIC_KEY ?? null,
      maintenance: process.env.MAINTENANCE === 'true',
      features: {},
    },
    { headers: { 'Cache-Control': 'no-store' } },
  );
}
