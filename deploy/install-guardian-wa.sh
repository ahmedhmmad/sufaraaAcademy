#!/usr/bin/env bash
# مؤقّت ملخصات أولياء الأمور بواتساب (D146، spec/59). يُشغَّل كـ root من مجلد deploy.
#   bash install-guardian-wa.sh            يولّد الرمز السري (مرة واحدة) ويربطه بخدمة الويب، ويثبّت المؤقّت ويشغّله
#   bash install-guardian-wa.sh --remove   يوقف المؤقّت (تبقى الملخصات في الانتظار حتى يعود)
# الرمز في /etc/sufaraa/guardian-wa.env وحده، ولا يُطبع ولا يدخل النسخ الاحتياطية. الإرسال يحتاج مفتاح SendWhats (install-sendwhats-key.sh).
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "شغّله كـ root"; exit 1; }
cd "$(dirname "$0")"
F=/etc/sufaraa/guardian-wa.env
D=/etc/systemd/system/sufraa-web.service.d/guardian-wa.conf

if [ "${1:-}" = "--remove" ]; then
  systemctl disable --now sufaraa-guardian-wa.timer 2>/dev/null || true
  echo "أُوقف مؤقّت ملخصات أولياء الأمور."; exit 0
fi

mkdir -p /etc/sufaraa; chmod 700 /etc/sufaraa
if [ ! -s "$F" ]; then
  ( umask 077; printf 'GUARDIAN_WA_CRON_SECRET=%s\n' "$(openssl rand -hex 32)" > "$F" )
fi
chown root:root "$F"; chmod 600 "$F"
mkdir -p "$(dirname "$D")"
printf '[Service]\nEnvironmentFile=%s\n' "$F" > "$D"
install -m 644 sufaraa-guardian-wa.service sufaraa-guardian-wa.timer /etc/systemd/system/
systemctl daemon-reload
if systemctl is-active --quiet sufraa-web; then systemctl restart sufraa-web; echo "أُعيد تشغيل خدمة الويب."; fi
systemctl enable --now sufaraa-guardian-wa.timer
echo "المؤقّت يعمل كل 5 دقائق: systemctl list-timers sufaraa-guardian-wa.timer"
