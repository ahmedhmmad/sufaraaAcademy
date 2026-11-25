// تنزيل تطبيق المعلم (أندرويد) من صفحة الدخول (D172). عام بلا دخول: التطبيق نفسه يطلب الدخول.
// 404 إن لم يُنشر ملف بعد (deploy/publish-app.sh).
import { createReadStream } from 'node:fs';
import { Readable } from 'node:stream';
import { NextResponse } from 'next/server';
import { appDownload } from '@/lib/server/app-download';

export const runtime = 'nodejs';
export const dynamic = 'force-dynamic';

export async function GET() {
  const app = appDownload();
  if (!app) return NextResponse.json({ code: 'not_found' }, { status: 404 });
  const name = `sufaraa-app${app.version ? `-${app.version}` : ''}.apk`;
  const body = Readable.toWeb(createReadStream(app.path)) as ReadableStream<Uint8Array>;
  return new Response(body, {
    headers: {
      'content-type': 'application/vnd.android.package-archive',
      'content-length': String(app.size),
      'content-disposition': `attachment; filename="${name}"`,
      'cache-control': 'no-cache',
      'x-content-type-options': 'nosniff',
    },
  });
}
