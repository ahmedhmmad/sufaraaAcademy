#!/usr/bin/env bash
# كلمة المرور الافتراضية الموحَّدة (D170، spec/69) للحسابات الجديدة وإعادة التعيين، مع إلزام تغييرها بعد أول دخول.
# يُشغَّل كـ root من مجلد deploy:
#   bash install-default-password.sh            يطلبها (لا تظهر على الشاشة ولا تُحفظ في سجل الأوامر)، ويربطها بخدمة الويب
#   bash install-default-password.sh --check    يتحقق أنها مضبوطة (دون طباعتها)
#   bash install-default-password.sh --remove   يعيد الكلمة العشوائية لكل حساب
# الكلمة في /etc/sufaraa/default-password.env (لا في /opt/sufraa/app.env: provision.sh يعيد كتابته)، ولا تُكتب في محادثة أو مستودع.
# لا تُستعمل لمن له دور عام (مدير، مشرف عام، سكرتير...): يبقى له الكلمة العشوائية.
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "شغّله كـ root"; exit 1; }
F=/etc/sufaraa/default-password.env
D=/etc/systemd/system/sufraa-web.service.d/default-password.conf
mkdir -p /etc/sufaraa; chmod 700 /etc/sufaraa

restart() { systemctl daemon-reload; if systemctl is-active --quiet sufraa-web; then systemctl restart sufraa-web; echo "أُعيد تشغيل خدمة الويب."; fi; }

if [ "${1:-}" = "--remove" ]; then
  rm -f "$F" "$D"; restart; echo "أُزيلت الكلمة الافتراضية: تعود الكلمة العشوائية لكل حساب جديد أو معاد تعيينه."; exit 0
fi

if [ "${1:-}" = "--check" ]; then
  [ -s "$F" ] || { echo "لا كلمة افتراضية بعد"; exit 1; }
  n=$(sed -n 's/^DEFAULT_TEMP_PASSWORD=//p' "$F" | tr -d '\n' | wc -c)
  [ "$n" -ge 8 ] || { echo "الكلمة المحفوظة أقصر من 8 أحرف"; exit 1; }
  [ -s "$D" ] || { echo "الكلمة محفوظة لكنها غير مربوطة بخدمة الويب"; exit 1; }
  echo "الكلمة الافتراضية مضبوطة ($n أحرف) ومربوطة بخدمة الويب."
  exit 0
fi

read -r -s -p "اكتب كلمة المرور الافتراضية (8 أحرف على الأقل) ثم Enter: " P1; echo
read -r -s -p "أعد كتابتها: " P2; echo
[ "$P1" = "$P2" ] || { echo "الكلمتان غير متطابقتين، لم يُحفظ شيء"; exit 1; }
[ ${#P1} -ge 8 ] || { echo "أقل من 8 أحرف، لم يُحفظ شيء"; exit 1; }
case "$P1" in *[[:space:]]*|*\'*|*\"*|*\\*|*\$*|*\`*) echo "لا مسافات ولا علامات اقتباس ولا \\ ولا \$ ولا \`، لم يُحفظ شيء"; exit 1 ;; esac
( umask 077; printf 'DEFAULT_TEMP_PASSWORD=%s\n' "$P1" > "$F" )
chown root:root "$F"; chmod 600 "$F"
mkdir -p "$(dirname "$D")"
printf '[Service]\nEnvironmentFile=%s\n' "$F" > "$D"
restart
bash "$0" --check
