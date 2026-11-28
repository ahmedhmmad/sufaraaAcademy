#!/usr/bin/env bash
# نشر إصدار من الويب (يعمل على الخادم كـ root): بناء ثم تبديل رمزي ثم إعادة التشغيل مع التراجع عند الفشل.
#   bash release.sh /path/to/sufraa-source.tar.gz
set -euo pipefail
# D198: نشر واحد في كل مرة؛ نشر ثانٍ أثناء نشر جارٍ يفشل فوراً بدل أن يتداخل معه
exec 9>/var/lock/sufaraa-release.lock
flock -n 9 || { echo "نشر آخر جارٍ على الخادم؛ أعد المحاولة بعد انتهائه"; exit 1; }
TARBALL="${1:?المسار إلى أرشيف الكود}"
ROOT=/opt/sufraa
TS=$(date +%Y%m%d%H%M%S)
REL=$ROOT/releases/$TS
mkdir -p "$REL/src"
tar -xzf "$TARBALL" -C "$REL/src"
cd "$REL/src"

set -a; . "$ROOT/app.env"; set +a
corepack prepare pnpm@9.15.0 --activate >/dev/null 2>&1 || npm i -g pnpm@9.15.0 >/dev/null
pnpm install --frozen-lockfile
# المتغيرات NEXT_PUBLIC_* ووكيل Supabase تُثبَّت وقت البناء
export NEXT_OUTPUT=standalone SUPABASE_PROXY_TARGET=http://127.0.0.1:8000 NEXT_TELEMETRY_DISABLED=1
pnpm --filter @sufraa/web build

STANDALONE="$REL/src/apps/web/.next/standalone"
SERVER_JS=$(find "$STANDALONE" -name server.js -not -path '*/node_modules/*' | head -1)
[ -n "$SERVER_JS" ] || { echo "لم يُنتج البناء server.js"; exit 1; }
APPDIR=$(dirname "$SERVER_JS")
# المحتوى لا المجلد (cp -r ينسخ داخل مجلد قائم: public/public)؛ والبناء قد يُنشئ public جزئياً
# حين يتتبّع ملفاً منه (مولّد الشهادات يقرأ الشعار)، فاختفى الشعار (404) في إصدار سابق
mkdir -p "$APPDIR/.next/static" "$APPDIR/public"
cp -r apps/web/.next/static/. "$APPDIR/.next/static/"
cp -r apps/web/public/. "$APPDIR/public/"

# الحزمة المستقلة تحتاج node_modules في جذرها: ننقل الجذر كاملاً ونشير إلى مجلد التطبيق برابط ثابت (app)
REL_APP=${APPDIR#"$STANDALONE"}; REL_APP=${REL_APP#/}; REL_APP=${REL_APP:-.}
mv "$STANDALONE" "$REL/standalone"
ln -sfn "$REL_APP" "$REL/standalone/app"
chown -R sufraa:sufraa "$REL/standalone"

PREV=$(readlink -f "$ROOT/current" 2>/dev/null || true)
ln -sfn "$REL/standalone" "$ROOT/current"
systemctl restart sufraa-web
for i in $(seq 1 20); do
  code=$(curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:3000/login || true)
  [ "$code" = 200 ] && { echo "الإصدار $TS يعمل"; ls -1dt "$ROOT"/releases/* | tail -n +4 | xargs -r rm -rf; exit 0; }
  sleep 2
done
echo "فشل الإقلاع: تراجع"
[ -n "$PREV" ] && ln -sfn "$PREV" "$ROOT/current" && systemctl restart sufraa-web
journalctl -u sufraa-web --no-pager -n 30
exit 1
