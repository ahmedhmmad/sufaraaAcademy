#!/usr/bin/env bash
# نشر تطبيق المعلم (أندرويد) للتنزيل من صفحة الدخول (D172). يُشغَّل كـ root على الخادم:
#   bash publish-app.sh /path/to/sufaraa-app-0.5.0-arm64.apk 0.5.0
#   bash publish-app.sh --remove        يخفي زر التنزيل
# الملف في /opt/sufraa/downloads (خارج الإصدارات فلا يمسحه release.sh، وخارج المستودع)، يقرؤه خادم الويب (المستخدم sufraa).
# لا يحتاج إعادة بناء الويب: صفحة الدخول تقرأ الملف عند كل طلب.
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "شغّله كـ root"; exit 1; }
DIR=/opt/sufraa/downloads

if [ "${1:-}" = "--remove" ]; then
  rm -f "$DIR/sufaraa-app.apk" "$DIR/app.json"; echo "أُخفي زر تنزيل التطبيق."; exit 0
fi

APK=${1:?مسار ملف APK}
VER=${2:?رقم الإصدار مثل 0.5.0}
[[ "$VER" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "رقم الإصدار بصيغة 0.5.0"; exit 1; }
[ -s "$APK" ] || { echo "الملف غير موجود أو فارغ: $APK"; exit 1; }
# ملف APK أرشيف zip يبدأ بـ PK
[ "$(head -c 2 "$APK")" = "PK" ] || { echo "ليس ملف APK صالحاً"; exit 1; }

install -d -m 755 -o root -g root "$DIR"
install -m 644 -o root -g root "$APK" "$DIR/sufaraa-app.apk.new"
mv -f "$DIR/sufaraa-app.apk.new" "$DIR/sufaraa-app.apk"
printf '{"version":"%s","published_at":"%s"}\n' "$VER" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" > "$DIR/app.json"
chmod 644 "$DIR/app.json"
echo "نُشر التطبيق $VER ($(du -h "$DIR/sufaraa-app.apk" | cut -f1)). الرابط: /api/v1/app/download"
