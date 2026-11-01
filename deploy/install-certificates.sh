#!/usr/bin/env bash
# الشهادات (المرحلة 8، D91، D14): يُشغَّل كـ root من مجلد deploy مرة واحدة بعد provision.sh (آمن عند التكرار).
#   bash install-certificates.sh          متصفح Chromium الخفي لرسم الشهادات، ومفتاح الختم Ed25519 (لا يغيّر مفتاحاً قائماً أبداً)
#   bash install-certificates.sh --show   يعرض مفتاح الختم لحفظ نسختيه (كمفتاح الهوية، D82-2)
# المفتاح في /etc/sufaraa/cert.env خارج النسخ الاحتياطية. فقده لا يُبطل الشهادات الصادرة (المفتاح العام يُحفظ معها في
# CERT_SEAL_PUBLIC_KEYS)، لكن تدويره يحتاج نشر العام القديم؛ فاحفظه.
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "شغّله كـ root"; exit 1; }
ROOT=/opt/sufraa
F=/etc/sufaraa/cert.env
mkdir -p /etc/sufaraa; chmod 700 /etc/sufaraa
if [ "${1:-}" = "--show" ]; then
  [ -s "$F" ] || { echo "لا مفتاح بعد"; exit 1; }
  echo "احفظ الأسطر التالية كاملة في مدير كلمات المرور، ونسخة مطبوعة عند الشخص الثاني:"; cat "$F"; exit 0
fi

# 1) مفتاح الختم
if [ -s "$F" ]; then
  echo "مفتاح الختم موجود مسبقاً ($F): لم يتغير."
else
  TMP=$(mktemp); trap 'shred -u "$TMP" 2>/dev/null || rm -f "$TMP"' EXIT
  openssl genpkey -algorithm ed25519 -outform DER -out "$TMP"
  PRIV=$(base64 -w0 < "$TMP")
  PUB=$(openssl pkey -inform DER -in "$TMP" -pubout -outform DER | base64 -w0)
  ( umask 077; printf 'CERT_SEAL_KEY=%s\nCERT_SEAL_KEY_ID=k1\nCERT_SEAL_PUBLIC_KEYS={"k1":"%s"}\n' "$PRIV" "$PUB" > "$F" )
  echo "وُلِّد مفتاح ختم جديد في $F"
fi
chown root:root "$F"; chmod 600 "$F"
mkdir -p /etc/systemd/system/sufraa-web.service.d
printf '[Service]\nEnvironmentFile=%s\n' "$F" > /etc/systemd/system/sufraa-web.service.d/cert.conf

# 2) Chromium الخفي بإصدار playwright-core الذي في الإصدار الحالي، في مجلد دائم خارج الإصدارات
APP=$(readlink -f "$ROOT/current/app")
[ -d "$APP" ] || { echo "لا إصدار حالي: شغّل release.sh أولاً ثم أعد هذا السكربت"; exit 1; }
mkdir -p "$ROOT/browsers"
# cli.js لا تحمله الحزمة المستقلة (البناء يتتبّع ما يُستورد فقط)؛ نأخذه من مصدر الإصدار نفسه (فيه node_modules كاملة
# بالإصدار المقفل نفسه)، فيطابق المتصفح ما يتوقعه playwright-core وقت التشغيل
REL=$(dirname "$(readlink -f "$ROOT/current")")
PW=$(find "$REL/src/node_modules/.pnpm" -maxdepth 4 -path '*playwright-core/cli.js' 2>/dev/null | head -1)
[ -n "$PW" ] || { echo "لم يُعثر على playwright-core في مصدر الإصدار ($REL/src): أعد النشر من main المحدَّث"; exit 1; }
echo "playwright-core: $PW"
node "$PW" install-deps chromium
PLAYWRIGHT_BROWSERS_PATH="$ROOT/browsers" node "$PW" install chromium
chown -R sufraa:sufraa "$ROOT/browsers"
mkdir -p "$ROOT/data/certificates" "$ROOT/data/signatures"
chown sufraa:sufraa "$ROOT/data/certificates" "$ROOT/data/signatures"; chmod 700 "$ROOT/data/certificates" "$ROOT/data/signatures"

systemctl daemon-reload
if systemctl is-active --quiet sufraa-web; then systemctl restart sufraa-web; echo "أُعيد تشغيل خدمة الويب."; fi
echo "تم. التالي: احفظ نسختي مفتاح الختم:  bash $0 --show"
