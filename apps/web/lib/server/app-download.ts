// تطبيق المعلم للتنزيل من صفحة الدخول (D172). الملف خارج الإصدارات والمستودع: مجلد دائم على الخادم
// (APP_DOWNLOAD_DIR، الافتراضي /opt/sufraa/downloads) فيه sufaraa-app.apk وapp.json ({version})،
// يضعهما deploy/publish-app.sh. خادم فقط (node:fs).
import { statSync, readFileSync } from 'node:fs';
import { join } from 'node:path';

export const APK_NAME = 'sufaraa-app.apk';

export interface AppDownload {
  path: string;
  version: string | null;
  size: number;
}

/** معلومات الملف المنشور، أو null إن لم يُنشر (فلا يظهر زر التنزيل). */
export function appDownload(dir = process.env.APP_DOWNLOAD_DIR || '/opt/sufraa/downloads'): AppDownload | null {
  const path = join(dir, APK_NAME);
  let size: number;
  try {
    const st = statSync(path);
    if (!st.isFile() || st.size === 0) return null;
    size = st.size;
  } catch {
    return null;
  }
  let version: string | null = null;
  try {
    const meta = JSON.parse(readFileSync(join(dir, 'app.json'), 'utf8')) as { version?: unknown };
    version = typeof meta.version === 'string' && /^\d+\.\d+\.\d+$/.test(meta.version) ? meta.version : null;
  } catch {
    version = null;
  }
  return { path, version, size };
}
