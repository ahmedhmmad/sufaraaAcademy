#!/usr/bin/env bash
# مفتاح خدمة SendWhats (D133، spec/52) لإرسال واتساب آلياً لمستلمي الكتب والمحاضر. يُشغَّل كـ root من مجلد deploy.
#   bash install-sendwhats-key.sh            يطلب المفتاح (لا يظهر على الشاشة ولا يُحفظ في سجل الأوامر)، ويربطه بخدمة الويب
#   bash install-sendwhats-key.sh --check    يتحقق أن المفتاح يصل إلى SendWhats دون إرسال شيء
#   bash install-sendwhats-key.sh --remove   يوقف الإرسال الآلي (يبقى زر واتساب اليدوي)
# المفتاح في /etc/sufaraa/sendwhats.env (لا في /opt/sufraa/app.env: provision.sh يعيد كتابته)، ولا يدخل النسخ الاحتياطية.
# المفتاح يُنشأ من إعدادات مؤسسة الأكاديمية في SendWhats (API keys)، ولا يُرسل في محادثة أو بريد.
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "شغّله كـ root"; exit 1; }
F=/etc/sufaraa/sendwhats.env
D=/etc/systemd/system/sufraa-web.service.d/sendwhats.conf
URL=${SENDWHATS_URL:-http://127.0.0.1:4100}
mkdir -p /etc/sufaraa; chmod 700 /etc/sufaraa

restart() { systemctl daemon-reload; if systemctl is-active --quiet sufraa-web; then systemctl restart sufraa-web; echo "أُعيد تشغيل خدمة الويب."; fi; }

if [ "${1:-}" = "--remove" ]; then
  rm -f "$F" "$D"; restart; echo "أُوقف الإرسال الآلي بواتساب."; exit 0
fi

if [ "${1:-}" = "--check" ]; then
  [ -s "$F" ] || { echo "لا مفتاح بعد"; exit 1; }
  # shellcheck disable=SC1090
  set -a; . "$F"; set +a
  code=$(curl -s -o /dev/null -w "%{http_code}" -H "x-api-key: $SENDWHATS_API_KEY" "$SENDWHATS_URL/api/v1/external/batches/sufraa-key-check" || true)
  case "$code" in
    404) echo "المفتاح صالح ويصل إلى SendWhats ($SENDWHATS_URL)." ;;
    401) echo "المفتاح غير صالح أو أُلغي."; exit 1 ;;
    403) echo "مؤسسة SendWhats موقوفة."; exit 1 ;;
    *)   echo "تعذّر الوصول إلى SendWhats ($SENDWHATS_URL): HTTP $code"; exit 1 ;;
  esac
  exit 0
fi

read -r -s -p "الصق مفتاح SendWhats ثم Enter: " KEY; echo
KEY=$(printf '%s' "$KEY" | tr -d '[:space:]')
[ ${#KEY} -ge 16 ] || { echo "المفتاح قصير، لم يُحفظ شيء"; exit 1; }
case "$KEY" in *[!A-Za-z0-9_.-]*) echo "المفتاح فيه رموز غير متوقعة، لم يُحفظ شيء"; exit 1 ;; esac
( umask 077; printf 'SENDWHATS_URL=%s\nSENDWHATS_API_KEY=%s\n' "$URL" "$KEY" > "$F" )
chown root:root "$F"; chmod 600 "$F"
mkdir -p "$(dirname "$D")"
printf '[Service]\nEnvironmentFile=%s\n' "$F" > "$D"
restart
bash "$0" --check
