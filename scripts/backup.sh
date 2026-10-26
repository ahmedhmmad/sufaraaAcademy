#!/usr/bin/env bash
# نسخ احتياطي لقاعدة بيانات Supabase بالطريقة الرسمية (docs/ops/backup-restore.md):
#   roles.sql + schema.sql + data.sql (--use-copy) + لقطة catalog + بيان (manifest) بالهاشات،
#   ثم ضغط وتشفير، ثم رفع اختياري إلى تخزين خارجي، ثم نبضة مراقبة.
#
# المصدر:   SUPABASE_DB_URL=postgresql://...   (سحابة أو VPS)    أو بدونه: القاعدة المحلية (--local)
# التشفير:  AGE_RECIPIENTS="age1... age1..."   (الموصى به: مفتاحان لشخصين مخوَّلين)
#           أو BACKUP_PASSPHRASE_FILE=ملف     (openssl AES-256، بديل عند عدم توفر age)
#           ولا يُسمح بنسخة غير مشفرة إلا بـ ALLOW_UNENCRYPTED=1 (للتجارب المحلية فقط)
# لقطة الـ catalog تحتاج psql: على المضيف (postgresql-client) أو DB_CONTAINER مع CONTAINER_RT.
# اختياري: BACKUP_DIR (backups)، RCLONE_REMOTE (remote:bucket/path)، BACKUP_HEARTBEAT_URL.
set -euo pipefail
export MSYS_NO_PATHCONV=1
cd "$(dirname "$0")/.."

BACKUP_DIR="${BACKUP_DIR:-backups}"
RT="${CONTAINER_RT:-podman}"
SUPABASE="${SUPABASE_CMD:-npx --yes supabase@latest}"
TS="$(date -u +%Y%m%dT%H%M%SZ)"
WORK="$(mktemp -d)"
WORKW="$(cygpath -m "$WORK" 2>/dev/null || echo "$WORK")"   # مسار بصيغة ويندوز للأدوات غير الـ POSIX (supabase CLI، node)
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$BACKUP_DIR"
BACKUP_DIR="$(cygpath -m "$BACKUP_DIR" 2>/dev/null || echo "$BACKUP_DIR")"   # openssl/age برامج ويندوز: تلزمها الصيغة الأصلية

if [ -z "${AGE_RECIPIENTS:-}" ] && [ -z "${BACKUP_PASSPHRASE_FILE:-}" ] && [ "${ALLOW_UNENCRYPTED:-0}" != "1" ]; then
  echo "رفض: لا تشفير. اضبط AGE_RECIPIENTS أو BACKUP_PASSPHRASE_FILE (أو ALLOW_UNENCRYPTED=1 للتجارب)." >&2
  exit 2
fi

if [ -n "${SUPABASE_DB_URL:-}" ]; then SRC=(--db-url "$SUPABASE_DB_URL"); SRC_KIND=remote; else SRC=(--local); SRC_KIND=local; fi

psql_src() {
  if [ -n "${DB_CONTAINER:-}" ]; then
    $RT ${CONTAINER_CONNECTION:+--connection "$CONTAINER_CONNECTION"} exec -i "$DB_CONTAINER" psql -U postgres -d postgres -v ON_ERROR_STOP=1 "$@"
  else
    psql "$SUPABASE_DB_URL" -v ON_ERROR_STOP=1 "$@"
  fi
}

echo "[1/5] تصدير roles / schema / data"
$SUPABASE db dump "${SRC[@]}" -f "$WORKW/roles.sql" --role-only >/dev/null
$SUPABASE db dump "${SRC[@]}" -f "$WORKW/schema.sql" >/dev/null
$SUPABASE db dump "${SRC[@]}" -f "$WORKW/data.sql" --use-copy --data-only >/dev/null
for f in roles schema data; do
  [ -s "$WORK/$f.sql" ] || { echo "ملف $f.sql فارغ: النسخة فاشلة" >&2; exit 1; }
done

echo "[2/5] لقطة catalog وبصمات الصفوف ووقت النسخة"
psql_src -At -f - < scripts/catalog-snapshot.sql > "$WORK/catalog.json"
psql_src -At -f - < scripts/row-checksums.sql > "$WORK/rows.json"
psql_src -Atc "select now()" > "$WORK/taken_at.txt"
node -e 'JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"))' "$WORKW/catalog.json" \
  || { echo "لقطة catalog غير صالحة" >&2; exit 1; }

echo "[3/5] البيان (manifest)"
{
  echo "{"
  echo "  \"created_utc\": \"$TS\","
  echo "  \"postgres\": \"$(psql_src -Atc 'show server_version' | tr -d '\r')\","
  echo "  \"source\": \"$SRC_KIND\","
  echo "  \"git_commit\": \"$(git rev-parse HEAD 2>/dev/null || echo unknown)$(git diff --quiet HEAD -- supabase/migrations 2>/dev/null || echo '+uncommitted')\","
  echo "  \"migrations_sha256\": \"$(cat supabase/migrations/*.sql | tr -d '\r' | sha256sum | cut -d' ' -f1)\","
  echo "  \"files\": {"
  first=1
  for f in roles.sql schema.sql data.sql catalog.json rows.json taken_at.txt; do
    [ $first = 1 ] || echo ","
    first=0
    printf '    "%s": "%s"' "$f" "$(sha256sum "$WORK/$f" | cut -d' ' -f1)"
  done
  echo
  echo "  }"
  echo "}"
} > "$WORK/manifest.json"

echo "[4/5] ضغط وتشفير"
tar -C "$WORK" -czf "$WORK/payload.tar.gz" roles.sql schema.sql data.sql catalog.json rows.json taken_at.txt manifest.json
if [ -n "${AGE_RECIPIENTS:-}" ]; then
  args=()
  for r in $AGE_RECIPIENTS; do args+=(-r "$r"); done
  OUT="$BACKUP_DIR/sufraa-$TS.tar.gz.age"
  age "${args[@]}" -o "$OUT" "$WORKW/payload.tar.gz"
elif [ -n "${BACKUP_PASSPHRASE_FILE:-}" ]; then
  OUT="$BACKUP_DIR/sufraa-$TS.tar.gz.enc"
  openssl enc -aes-256-cbc -pbkdf2 -iter 600000 -salt -pass "file:$BACKUP_PASSPHRASE_FILE" -in "$WORKW/payload.tar.gz" -out "$OUT"
else
  OUT="$BACKUP_DIR/sufraa-$TS.tar.gz"
  cp "$WORK/payload.tar.gz" "$OUT"
  echo "تحذير: نسخة غير مشفرة (ALLOW_UNENCRYPTED=1)" >&2
fi
sha256sum "$OUT" | cut -d' ' -f1 > "$OUT.sha256"

echo "[5/5] رفع ونبضة مراقبة"
if [ -n "${RCLONE_REMOTE:-}" ]; then
  rclone copy "$OUT" "$RCLONE_REMOTE" && rclone copy "$OUT.sha256" "$RCLONE_REMOTE"
fi
if [ -n "${BACKUP_HEARTBEAT_URL:-}" ]; then
  curl -fsS -m 10 "$BACKUP_HEARTBEAT_URL" >/dev/null || echo "تحذير: فشلت نبضة المراقبة" >&2
fi

echo "تمت النسخة: $OUT ($(du -h "$OUT" | cut -f1))"
