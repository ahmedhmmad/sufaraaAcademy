#!/usr/bin/env bash
# مؤقّت مزامنة الركيزة اليومية (D231، spec/93 §5). يُشغَّل كـ root من مجلد deploy.
#   bash install-rakeeza-sync.sh            يولّد الرمز السري (مرة واحدة) ويربطه بخدمة الويب، ويثبّت المؤقّت ويشغّله
#   bash install-rakeeza-sync.sh --remove   يوقف المؤقّت («مزامنة الآن» من الصفحة تبقى تعمل)
# الرمز في /etc/sufaraa/rakeeza-sync.env وحده، ولا يُطبع ولا يدخل النسخ الاحتياطية. مفتاح الركيزة نفسه في القاعدة مشفّراً (من الصفحة).
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "شغّله كـ root"; exit 1; }
cd "$(dirname "$0")"
F=/etc/sufaraa/rakeeza-sync.env
D=/etc/systemd/system/sufraa-web.service.d/rakeeza-sync.conf

if [ "${1:-}" = "--remove" ]; then
  systemctl disable --now sufaraa-rakeeza-sync.timer 2>/dev/null || true
  echo "أُوقف مؤقّت مزامنة الركيزة."; exit 0
fi

mkdir -p /etc/sufaraa; chmod 700 /etc/sufaraa
if [ ! -s "$F" ]; then
  ( umask 077; printf 'RAKEEZA_CRON_SECRET=%s\n' "$(openssl rand -hex 32)" > "$F" )
fi
chown root:root "$F"; chmod 600 "$F"
mkdir -p "$(dirname "$D")"
printf '[Service]\nEnvironmentFile=%s\n' "$F" > "$D"
install -m 644 sufaraa-rakeeza-sync.service sufaraa-rakeeza-sync.timer /etc/systemd/system/
systemctl daemon-reload
if systemctl is-active --quiet sufraa-web; then systemctl restart sufraa-web; echo "أُعيد تشغيل خدمة الويب."; fi
systemctl enable --now sufaraa-rakeeza-sync.timer
echo "المؤقّت يطرق كل ساعة ويشغّل المزامنة في موعد الجدولة المضبوط في الصفحة: systemctl list-timers sufaraa-rakeeza-sync.timer"
