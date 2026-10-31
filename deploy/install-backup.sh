#!/usr/bin/env bash
# تثبيت النسخ الاحتياطي اليومي على الخادم (D82، spec/19). يُشغَّل كـ root من مجلد deploy في نسخة الكود:
#   bash install-backup.sh
# يتطلب مسبقاً: /etc/sufaraa/r2.env و /etc/sufaraa/backup-recipients.txt (انظر deploy/README.md §النسخ الاحتياطي).
set -euo pipefail
cd "$(dirname "$0")"
[ "$(id -u)" = 0 ] || { echo "شغّله كـ root"; exit 1; }
for f in /etc/sufaraa/r2.env /etc/sufaraa/backup-recipients.txt; do
  [ -s "$f" ] || { echo "مفقود: $f"; exit 1; }
  chown root:root "$f"; chmod 600 "$f"
done
chmod 700 /etc/sufaraa
command -v age >/dev/null || apt-get install -y age
command -v rclone >/dev/null || apt-get install -y rclone
install -m 700 -o root -g root backup-server.sh /usr/local/sbin/sufaraa-backup
install -m 700 -o root -g root restore-drill-server.sh /usr/local/sbin/sufaraa-restore-drill
install -m 644 sufaraa-backup.service sufaraa-backup.timer /etc/systemd/system/
systemctl daemon-reload
systemctl enable --now sufaraa-backup.timer
echo "تشغيل أول نسخة الآن للتحقق…"
if systemctl start sufaraa-backup.service; then
  journalctl -u sufaraa-backup -n 8 --no-pager
  echo "تم. الموعد القادم:"; systemctl list-timers sufaraa-backup.timer --no-pager | head -2
else
  journalctl -u sufaraa-backup -n 30 --no-pager; exit 1
fi
