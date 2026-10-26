#!/usr/bin/env bash
# تمرين استعادة كامل ومؤتمت (بوابة المرحلة 1، ويتكرر شهرياً بعد الإطلاق، docs/ops/backup-restore.md §3):
#   نسخة من القاعدة المحلية ← هدف نظيف (مشروع Supabase ثانٍ في .rehearsal) ← تشغيل تجريبي (0 أخطاء مطلوبة)
#   ← استعادة نهائية ← كشف ref وإعادة تشغيل PostgREST ← restore-verify (بنية، بيانات، تدقيق، دخول).
# يفشل عند أي خلل. على Podman/WSL يلزم جسر المنافذ للهدف: node scripts/loopback-bridge.mjs 58321 58322
#
# اختياري: SOURCE_DB_CONTAINER (supabase_db_sufraa)، CONTAINER_CONNECTION، VERIFY_EMAIL و VERIFY_PASSWORD
# (مستخدم موجود في المصدر لفحص الدخول في الهدف)، BACKUP_PASSPHRASE_FILE (وإلا تُولَّد عبارة عشوائية مؤقتة).
set -euo pipefail
export MSYS_NO_PATHCONV=1
cd "$(dirname "$0")/.."

SOURCE="${SOURCE_DB_CONTAINER:-supabase_db_sufraa}"
TARGET=supabase_db_sufraa_restore
REH=.rehearsal
SUPA="${SUPABASE_CMD:-npx --yes supabase@latest}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
WORKW="$(cygpath -m "$WORK" 2>/dev/null || echo "$WORK")"
step() { printf '\n== %s\n' "$*"; }

# هدف بمنافذ وأسماء مختلفة، بلا migrations (المخطط يأتي من الاستعادة نفسها)
if [ ! -f "$REH/supabase/config.toml" ]; then
  mkdir -p "$REH/supabase"
  sed -e 's/^project_id = .*/project_id = "sufraa_restore"/' \
      -e 's/\b5432\([0-9]\)\b/5832\1/' \
      supabase/config.toml > "$REH/supabase/config.toml"
  # الاستوديو وصندوق البريد لا حاجة لهما، ومخطط ref لا يُكشف قبل الاستعادة
  sed -i -e '/^\[studio\]/,/^\[/ s/^enabled = true/enabled = false/' \
         -e '/^\[local_smtp\]/,/^\[/ s/^enabled = true/enabled = false/' "$REH/supabase/config.toml"
fi
reset_target() { ( cd "$REH" && set_schemas_cd "$1" && $SUPA stop --no-backup >/dev/null 2>&1 || true; $SUPA start >/dev/null 2>&1 ); }
set_schemas_cd() { sed -i "s|^schemas = \[.*\]|schemas = $1|" supabase/config.toml; }

if [ -z "${BACKUP_PASSPHRASE_FILE:-}" ]; then
  head -c 48 /dev/urandom | base64 > "$WORK/pass"
  BACKUP_PASSPHRASE_FILE="$WORKW/pass"
fi
export BACKUP_PASSPHRASE_FILE

step "1/5 نسخة من المصدر ($SOURCE)"
BACKUP_DIR="$WORK/backups" DB_CONTAINER="$SOURCE" bash scripts/backup.sh | tail -1
ARCHIVE="$(find "$WORK/backups" -maxdepth 1 -type f \( -name '*.enc' -o -name '*.age' \) | head -1)"
[ -n "$ARCHIVE" ] || { echo "فشل التمرين: لم تُنتَج نسخة" >&2; exit 1; }

step "2/5 تشغيل تجريبي على هدف نظيف (يجب 0 أخطاء)"
reset_target '["public"]'
dry="$(TARGET_DB_CONTAINER="$TARGET" bash scripts/restore.sh "$ARCHIVE" --dry-run 2>&1 | tail -20)" || { echo "$dry"; echo "فشل التمرين: restore.sh --dry-run انتهى بخطأ" >&2; exit 1; }
echo "$dry" | tail -8
echo "$dry" | grep -q "عدد الأخطاء: 0" || { echo "فشل التمرين: التشغيل التجريبي فيه أخطاء" >&2; exit 1; }

step "3/5 هدف نظيف ثم استعادة نهائية (معاملة واحدة)"
reset_target '["public"]'
EXPECTED_DIR="$WORKW/expected" TARGET_DB_CONTAINER="$TARGET" bash scripts/restore.sh "$ARCHIVE" | tail -2

step "4/5 كشف ref وإعادة تشغيل PostgREST (الترتيب المطلوب على الـ VPS)"
( cd "$REH" && set_schemas_cd '["public", "ref"]' && $SUPA stop >/dev/null 2>&1; $SUPA start >/dev/null 2>&1 )

step "5/5 التحقق"
ANON="$(sed -n 's/^NEXT_PUBLIC_SUPABASE_ANON_KEY=//p' apps/web/.env.local 2>/dev/null | tr -d '\r' || true)"
TARGET_DB_CONTAINER="$TARGET" EXPECTED_DIR="$WORKW/expected" \
  TARGET_API_URL="${TARGET_API_URL:-http://127.0.0.1:58321}" TARGET_ANON_KEY="${TARGET_ANON_KEY:-$ANON}" \
  VERIFY_EMAIL="${VERIFY_EMAIL:-}" VERIFY_PASSWORD="${VERIFY_PASSWORD:-}" \
  node scripts/restore-verify.mjs
