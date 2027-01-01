// كان يقدّم ملف APK (D172). التوزيع صار من Google Play وحده (D309)، والمسار باقٍ للروابط القديمة المتداولة.
import { NextResponse } from 'next/server';
import { PLAY_STORE_URL } from '@/lib/app-store';

export function GET() {
  return NextResponse.redirect(PLAY_STORE_URL, 302);
}
