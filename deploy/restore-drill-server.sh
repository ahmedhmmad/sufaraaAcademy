#!/usr/bin/env bash
# بروفة استعادة (D82، spec/19 أ4): تفك نسخة احتياطية وتستعيدها في حاوية Postgres مؤقتة منفصلة، ثم تطابق عدد صفوف كل جدول
# مع ما سُجّل وقت النسخ. **لا تلمس قاعدة الإنتاج**: الحاوية المؤقتة تُحذف في النهاية.
#
#   bash restore-drill-server.sh <ملف .tar.gz.age محلي | latest> <مسار المفتاح الخاص لـ age>
#
# المفتاح الخاص يُحضَر مؤقتاً (من فلاشة مثلاً) ثم يُحذف من الخادم بعد البروفة، فهو لا يبقى على الخادم أبداً.
# متغيرات: BACKUP_LOCAL_DIR (/var/backups/sufaraa)، DRILL_IMAGE (الافتراضي: صورة حاوية db في الإنتاج)،
#           DB_CONTAINER (لاستنتاج الصورة؛ الافتراضي من docker compose)
set -euo pipefail
umask 077
SRC=${1:?ملف النسخة أو latest}
KEY=${2:?مسار المفتاح الخاص لـ age}
LOCAL=${BACKUP_LOCAL_DIR:-/var/backups/sufaraa}
[ -r "$KEY" ] || { echo "لا يُقرأ المفتاح: $KEY" >&2; exit 2; }
if [ "$SRC" = latest ]; then SRC=$(ls -1t "$LOCAL"/sufaraa-*.tar.gz.age | head -1); fi
[ -r "$SRC" ] || { echo "لا يُقرأ الملف: $SRC" >&2; exit 2; }

if [ -z "${DRILL_IMAGE:-}" ]; then
  DBC=${DB_CONTAINER:-$(docker compose -f /opt/sufraa/stack/docker-compose.yml ps -q db)}
  DRILL_IMAGE=$(docker inspect --format '{{.Config.Image}}' "$DBC")
fi
WORK=$(mktemp -d)
NAME_C="sufaraa-restore-drill-$$"
cleanup() { docker rm -f "$NAME_C" >/dev/null 2>&1 || true; rm -rf "$WORK"; }
trap cleanup EXIT

echo "[1/5] فك التشفير: $(basename "$SRC")"
age -d -i "$KEY" -o "$WORK/b.tar.gz" "$SRC"
tar -C "$WORK" -xzf "$WORK/b.tar.gz"
DIR=$(find "$WORK" -mindepth 1 -maxdepth 1 -type d -name 'sufaraa-*' | head -1)

echo "[2/5] التحقق من الهاشات"
( cd "$DIR" && sha256sum -c --quiet MANIFEST.sha256 )

echo "[3/5] حاوية مؤقتة من $DRILL_IMAGE"
PW=$(openssl rand -hex 16)
docker run -d --name "$NAME_C" -e POSTGRES_PASSWORD="$PW" "$DRILL_IMAGE" >/dev/null
psql_() { docker exec -i -e PGPASSWORD="$PW" "$NAME_C" psql -U supabase_admin -d postgres -v ON_ERROR_STOP=1 -q "$@"; }
ok=0
for _ in $(seq 1 90); do
  if psql_ -Atc 'select 1' >/dev/null 2>&1; then ok=$((ok + 1)); else ok=0; fi
  [ "$ok" -ge 3 ] && break; sleep 1
done
[ "$ok" -ge 3 ] || { echo "الحاوية المؤقتة لم تجهز" >&2; exit 1; }

echo "[4/5] الاستعادة"
# مخطط auth في الصورة الجديدة بصيغة الصورة الأصلية، أما في الإنتاج فطوّرته هجرات GoTrue (أعمدة إضافية):
# النسخ إليه يفشل فيُستعاد auth.users فارغاً (كشفته بروفة الخادم 2026-10-31). القاعدة المؤقتة جديدة فارغة،
# فيُحذف auth ويُعاد إنشاؤه من النسخة بصيغته الحقيقية.
psql_ -c "drop schema if exists auth cascade;"
# الأدوار المخصصة أولاً (pg_dump لا يحملها)
if [ -s "$DIR/app-roles.txt" ]; then
  while read -r role; do
    [ -n "$role" ] && psql_ -c "do \$\$ begin create role \"$role\" nologin; exception when duplicate_object then null; end \$\$;"
  done < "$DIR/app-roles.txt"
fi
# بالمستخدم الإداري supabase_admin (كلمة مروره في الصورة = POSTGRES_PASSWORD): تُستعاد بيانات auth (الحسابات وكلمات المرور) بمالكيها.
# مخططات Supabase موجودة في الصورة؛ أخطاء «موجود مسبقاً» و«multiple primary keys» متوقعة وتُتجاهل، والحكم بالمطابقة أدناه.
# (لا --clean: قاعدة جديدة فارغة؛ و--clean يُسقط امتدادات مثل citext فتفشل جداول تعتمد عليها، كما كشفت البروفة الأولى)
docker exec -i -e PGPASSWORD="$PW" "$NAME_C" pg_restore -U supabase_admin -d postgres \
  < "$DIR/db.dump" > "$WORK/restore.log" 2>&1 || true

echo "[5/5] مطابقة عدد الصفوف"
psql_ -At -F' ' -c "$(cat <<'SQL'
select format('%I.%I', table_schema, table_name),
       (xpath('/row/c/text()', query_to_xml(format('select count(*) as c from %I.%I', table_schema, table_name), false, true, '')))[1]::text
from information_schema.tables
where (table_schema in ('public', 'private', 'audit', 'ref') or (table_schema = 'auth' and table_name in ('users', 'identities'))) and table_type = 'BASE TABLE'
order by 1
SQL
)" > "$WORK/restored-counts.txt"
if diff -u "$DIR/row-counts.txt" "$WORK/restored-counts.txt" > "$WORK/diff.txt"; then
  tables=$(wc -l < "$DIR/row-counts.txt"); rows=$(awk '{s+=$2} END {print s}' "$DIR/row-counts.txt")
  files=0; [ -f "$DIR/archive-files.tar" ] && files=$(tar -tf "$DIR/archive-files.tar" | grep -vc '/$' || true)
  echo "نجحت البروفة: $tables جدولاً و$rows صفاً مطابقة، و$files ملف أرشيف. ($(basename "$SRC"))"
else
  echo "فشلت المطابقة:" >&2; cat "$WORK/diff.txt" >&2; tail -20 "$WORK/restore.log" >&2; exit 1
fi
echo "تذكير: احذف المفتاح الخاص من الخادم الآن: shred -u $KEY"
