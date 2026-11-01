#!/usr/bin/env bash
# نسخ احتياطي يومي للخادم (D82، spec/19 الجزء أ): قاعدة البيانات + ملفات الأرشيف ← حزمة واحدة ← تشفير age ← Cloudflare R2.
# يعمل كـ root (تشغّله وحدة systemd: sufaraa-backup.timer). لا يحتوي أي سر؛ الأسرار في /etc/sufaraa (700، root):
#   /etc/sufaraa/r2.env                  R2_ACCESS_KEY_ID و R2_SECRET_ACCESS_KEY و R2_BUCKET و R2_ENDPOINT
#   /etc/sufaraa/backup-recipients.txt   المفاتيح العامة لـ age (سطر لكل شخص مخوَّل). المفاتيح الخاصة لا تكون على الخادم أبداً.
# لا تدخل النسخة أسرار الخادم (app.env، stack/.env، /etc/sufaraa) ولا مفتاح تشفير الهوية: فك النسخة لا يكشف أرقام الهوية.
#
# متغيرات اختيارية (للاختبار أو تغيير البيئة):
#   BACKUP_LOCAL_DIR (/var/backups/sufaraa)  KEEP_LOCAL (7)  KEEP_DAILY_DAYS (30)  KEEP_MONTHLY_DAYS (365)
#   DB_EXEC (الافتراضي: docker compose -f /opt/sufraa/stack/docker-compose.yml exec -T db)
#   ARCHIVE_DIR (/opt/sufraa/data/archive)  RCLONE_DEST (الافتراضي: :s3:$R2_BUCKET)  BACKUP_HEARTBEAT_URL
set -euo pipefail
umask 077

SECRETS=${SECRETS_DIR:-/etc/sufaraa}
LOCAL=${BACKUP_LOCAL_DIR:-/var/backups/sufaraa}
KEEP_LOCAL=${KEEP_LOCAL:-7}
KEEP_DAILY_DAYS=${KEEP_DAILY_DAYS:-30}
KEEP_MONTHLY_DAYS=${KEEP_MONTHLY_DAYS:-365}
ARCHIVE_DIR=${ARCHIVE_DIR:-/opt/sufraa/data/archive}
read -r -a DB_EXEC <<<"${DB_EXEC:-docker compose -f /opt/sufraa/stack/docker-compose.yml exec -T db}"
RECIPIENTS="$SECRETS/backup-recipients.txt"
TS=$(date -u +%Y%m%dT%H%M%SZ)
NAME="sufaraa-$TS"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

log() { echo "[backup $TS] $*"; }
fail() { echo "[backup $TS] فشل: $*" >&2; exit 1; }

command -v age >/dev/null || fail "الأداة age غير مثبتة (apt-get install -y age)"
command -v rclone >/dev/null || fail "الأداة rclone غير مثبتة"
[ -s "$RECIPIENTS" ] || fail "لا مفاتيح عامة في $RECIPIENTS"
grep -Eq '^age1[0-9a-z]{58}$' "$RECIPIENTS" || fail "$RECIPIENTS بلا مفتاح age1 صالح"
if grep -Ev '^(age1[0-9a-z]{58}|#.*|)$' "$RECIPIENTS" | grep -q .; then fail "سطر غير صالح في $RECIPIENTS"; fi

# ---------------------------------------------------------------- 1) قاعدة البيانات
log "تصدير قاعدة البيانات"
mkdir -p "$WORK/$NAME"
"${DB_EXEC[@]}" pg_dump -U postgres -Fc --no-password postgres > "$WORK/$NAME/db.dump"
[ -s "$WORK/$NAME/db.dump" ] || fail "ملف التصدير فارغ"
"${DB_EXEC[@]}" pg_restore --list < "$WORK/$NAME/db.dump" > /dev/null || fail "ملف التصدير غير قابل للقراءة (pg_restore --list)"
# العدد الدقيق لصفوف كل جدول في مخططات التطبيق: تطابقه بروفة الاستعادة (restore-drill-server.sh)
"${DB_EXEC[@]}" psql -U postgres -d postgres -At -F' ' -c "$(cat <<'SQL'
select format('%I.%I', table_schema, table_name),
       (xpath('/row/c/text()', query_to_xml(format('select count(*) as c from %I.%I', table_schema, table_name), false, true, '')))[1]::text
from information_schema.tables
where (table_schema in ('public', 'private', 'audit', 'ref') or (table_schema = 'auth' and table_name in ('users', 'identities'))) and table_type = 'BASE TABLE'
order by 1
SQL
)" > "$WORK/$NAME/row-counts.txt"
[ -s "$WORK/$NAME/row-counts.txt" ] || fail "تعذّر عدّ الصفوف"
# الأدوار المخصصة التي أنشأتها هجرات النظام (أسماء فقط، NOLOGIN، بلا كلمات مرور): pg_dump لا يحملها، والاستعادة تُنشئها أولاً
"${DB_EXEC[@]}" psql -U postgres -d postgres -At -c \
  "select rolname from pg_roles where not rolcanlogin and rolname !~ '^(pg_|supabase|authenticated$|anon$|service_role$|dashboard_user$|pgsodium|pgbouncer|authenticator$)' order by 1" \
  > "$WORK/$NAME/app-roles.txt"

# ---------------------------------------------------------------- 2) ملفات الأرشيف (المحاضر والتعاميم والخطط، D67)
if [ -d "$ARCHIVE_DIR" ]; then
  log "حزم ملفات الأرشيف"
  tar -C "$ARCHIVE_DIR" -cf "$WORK/$NAME/archive-files.tar" .
else
  log "لا مجلد أرشيف ($ARCHIVE_DIR): يُتجاوز"
fi
# الشهادات الصادرة وصور التوقيعات (D91): تدخل النسخة المشفرة (age) كملفات الأرشيف
DATA_DIR=$(dirname "$ARCHIVE_DIR")
for sub in certificates signatures; do
  if [ -d "$DATA_DIR/$sub" ]; then tar -C "$DATA_DIR/$sub" -cf "$WORK/$NAME/$sub-files.tar" .; fi
done

# ---------------------------------------------------------------- 3) البيان والحزمة والتشفير
( cd "$WORK/$NAME" && sha256sum -- * > MANIFEST.sha256 )
{ echo "created_utc=$TS"; echo "host=$(hostname)"; echo "pg_dump=$("${DB_EXEC[@]}" pg_dump --version | head -1)"; } > "$WORK/$NAME/INFO"
tar -C "$WORK" -czf "$WORK/$NAME.tar.gz" "$NAME"
age -R "$RECIPIENTS" -o "$WORK/$NAME.tar.gz.age" "$WORK/$NAME.tar.gz"
FILE="$WORK/$NAME.tar.gz.age"
SIZE=$(stat -c %s "$FILE")
log "الحزمة المشفرة: $SIZE بايت"

# ---------------------------------------------------------------- 4) نسخة محلية (للاستعادة السريعة) مع تدوير
mkdir -p "$LOCAL"; chmod 700 "$LOCAL"
cp "$FILE" "$LOCAL/"
ls -1t "$LOCAL"/sufaraa-*.tar.gz.age 2>/dev/null | tail -n +$((KEEP_LOCAL + 1)) | xargs -r rm -f

# ---------------------------------------------------------------- 5) الرفع إلى R2 والتحقق
if [ -z "${RCLONE_DEST:-}" ]; then
  [ -r "$SECRETS/r2.env" ] || fail "لا ملف $SECRETS/r2.env"
  set -a; . "$SECRETS/r2.env"; set +a
  export RCLONE_S3_PROVIDER=Cloudflare RCLONE_S3_ACCESS_KEY_ID="$R2_ACCESS_KEY_ID" \
    RCLONE_S3_SECRET_ACCESS_KEY="$R2_SECRET_ACCESS_KEY" RCLONE_S3_ENDPOINT="$R2_ENDPOINT"
  RCLONE_DEST=":s3:$R2_BUCKET"
fi
# --s3-no-check-bucket: المفتاح مقيَّد بالـ bucket فلا يملك إنشاءه أو فحصه. والمحاولات تغطي 501 العابر في rclone 1.60 مع R2.
RC=(rclone --s3-no-check-bucket --retries 5 --low-level-retries 10 --config /dev/null)
upload() { # $1 = المجلد البعيد
  "${RC[@]}" copyto "$FILE" "$RCLONE_DEST/$1/$NAME.tar.gz.age"
  local got
  got=$("${RC[@]}" lsjson "$RCLONE_DEST/$1/$NAME.tar.gz.age" | grep -o '"Size":[0-9]*' | cut -d: -f2)
  [ "$got" = "$SIZE" ] || fail "التحقق بعد الرفع إلى $1: الحجم $got لا يطابق $SIZE"
  log "رُفع وتُحقق منه: $1/$NAME.tar.gz.age"
}
upload daily
[ "$(date -u +%d)" = "01" ] && upload monthly

# ---------------------------------------------------------------- 6) الاحتفاظ البعيد
"${RC[@]}" delete --min-age "${KEEP_DAILY_DAYS}d" "$RCLONE_DEST/daily" || log "تحذير: تعذّر تنظيف النسخ اليومية القديمة"
"${RC[@]}" delete --min-age "${KEEP_MONTHLY_DAYS}d" "$RCLONE_DEST/monthly" 2>/dev/null || true

[ -n "${BACKUP_HEARTBEAT_URL:-}" ] && curl -fsS -m 10 "$BACKUP_HEARTBEAT_URL" >/dev/null || true
log "تم بنجاح"
