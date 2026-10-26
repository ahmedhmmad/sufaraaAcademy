#!/usr/bin/env bash
# استعادة نسخة من scripts/backup.sh إلى قاعدة هدف (docs/ops/vps-migration.md §3).
#
#   bash scripts/restore.sh <النسخة> [--dry-run]
#
# المخطط:  افتراضياً من supabase/migrations (SCHEMA_FROM=migrations)، لا من schema.sql في النسخة.
#          السبب (كشفه restore-verify): pg_dump لا يعبّر عن "سحب" الامتيازات الافتراضية التي تمنحها صورة
#          Supabase لـ anon و authenticated عند إنشاء الجداول، ويفقد ALTER DEFAULT PRIVILEGES لمخططي private و audit،
#          فتخرج الاستعادة بوضع امتيازات أضعف من المصدر. الـ migrations هي مصدر الحقيقة، والبيانات وحدها من النسخة.
#          لذلك يجب أن تكون migrations مطابقة لوقت النسخة (يُفحص بصمتها من البيان). SCHEMA_FROM=dump للطوارئ فقط.
# الهدف (واحد منهما):  TARGET_DB_URL=postgresql://...   أو  TARGET_DB_CONTAINER=اسم_حاوية (مع CONTAINER_RT/CONTAINER_CONNECTION)
# فك التشفير:           AGE_IDENTITY_FILE=مفتاح.txt  أو  BACKUP_PASSPHRASE_FILE=ملف
# --dry-run: بلا معاملة واحدة ولا إيقاف عند أول خطأ، لكشف كل الأخطاء دفعة واحدة. **يغيّر الهدف**: أعد إنشاءه نظيفاً قبل النهائي.
# شرط: الهدف يعمل فيه GoTrue و Storage بإصدار مساوٍ أو أحدث من المصدر (أنشأا مخططي auth و storage)،
#      وإن كان PostgREST مضبوطاً على كشف المخطط ref فاجعله public فقط حتى تنتهي الاستعادة ثم أضف ref وأعد تشغيله.
set -euo pipefail
export MSYS_NO_PATHCONV=1
cd "$(dirname "$0")/.."

ARCHIVE="${1:?الاستخدام: bash scripts/restore.sh <النسخة> [--dry-run]}"
DRY="${2:-}"
RT="${CONTAINER_RT:-podman}"
SCHEMA_FROM="${SCHEMA_FROM:-migrations}"
WORK="$(mktemp -d)"
WORKW="$(cygpath -m "$WORK" 2>/dev/null || echo "$WORK")"   # مسار بصيغة ويندوز للأدوات غير الـ POSIX
trap 'rm -rf "$WORK"' EXIT

[ -f "$ARCHIVE" ] || { echo "النسخة غير موجودة: $ARCHIVE" >&2; exit 2; }
if [ -f "$ARCHIVE.sha256" ]; then
  [ "$(sha256sum "$ARCHIVE" | cut -d' ' -f1)" = "$(tr -d '\r\n ' < "$ARCHIVE.sha256")" ] \
    || { echo "هاش النسخة لا يطابق: تلف أو عبث" >&2; exit 1; }
fi

ARCHIVEW="$(cygpath -m "$ARCHIVE" 2>/dev/null || echo "$ARCHIVE")"   # openssl/age برامج ويندوز: تلزمها الصيغة الأصلية
case "$ARCHIVE" in
  *.age) age -d -i "${AGE_IDENTITY_FILE:?يلزم AGE_IDENTITY_FILE}" -o "$WORKW/payload.tar.gz" "$ARCHIVEW" ;;
  *.enc) openssl enc -d -aes-256-cbc -pbkdf2 -iter 600000 -pass "file:${BACKUP_PASSPHRASE_FILE:?يلزم BACKUP_PASSPHRASE_FILE}" -in "$ARCHIVEW" -out "$WORKW/payload.tar.gz" ;;
  *.tar.gz) cp "$ARCHIVE" "$WORK/payload.tar.gz" ;;
  *) echo "صيغة غير معروفة: $ARCHIVE" >&2; exit 2 ;;
esac
tar -C "$WORK" -xzf "$WORK/payload.tar.gz"

manifest() { sed -n "s/.*\"$1\": \"\([^\"]*\)\".*/\1/p" "$WORK/manifest.json"; }

# سلامة محتويات النسخة مقابل البيان
for f in roles.sql schema.sql data.sql catalog.json rows.json taken_at.txt; do
  [ "$(manifest "$f")" = "$(sha256sum "$WORK/$f" | cut -d' ' -f1)" ] || { echo "هاش $f لا يطابق البيان" >&2; exit 1; }
done

# مطابقة migrations لوقت النسخة
MIGRATIONS=(supabase/migrations/*.sql)
if [ "$SCHEMA_FROM" = "migrations" ]; then
  want="$(manifest migrations_sha256)"
  have="$(cat "${MIGRATIONS[@]}" | tr -d '\r' | sha256sum | cut -d' ' -f1)"
  [ -n "$want" ] || { echo "النسخة بلا بصمة migrations (قديمة): استخدم SCHEMA_FROM=dump" >&2; exit 1; }
  if [ "$want" != "$have" ]; then
    echo "رفض: migrations الحالية تختلف عمّا كانت وقت النسخة (git: $(manifest git_commit))." >&2
    echo "اجلب نفس الـ commit ثم أعد المحاولة، أو SCHEMA_FROM=dump مع مراجعة restore-verify." >&2
    exit 1
  fi
fi

# سطور خاصة بـ PostgreSQL 17 فقط، تُعلَّق إن كان الهدف أقدم (يُسجَّل التعديل)
if [ "${COMMENT_PG17_ONLY:-0}" = "1" ]; then
  sed -i 's/^SET transaction_timeout/-- &/' "$WORK/data.sql" "$WORK/schema.sql"
  echo "تنبيه: عُلِّقت أسطر transaction_timeout (هدف أقدم من PG17)"
fi

run_psql() {
  if [ -n "${TARGET_DB_CONTAINER:-}" ]; then
    $RT ${CONTAINER_CONNECTION:+--connection "$CONTAINER_CONNECTION"} exec -i "$TARGET_DB_CONTAINER" psql -U postgres -d postgres "$@"
  else
    psql "${TARGET_DB_URL:?يلزم TARGET_DB_URL أو TARGET_DB_CONTAINER}" "$@"
  fi
}

# --- معالجات توافق المنصة (كل تعديل يُطبع) ---
# 1) صلاحيات على بارامترات الخادم تحتاج superuser: تخص منصة Supabase نفسها وتأتي مع صورة الهدف
if grep -q '^GRANT SET ON PARAMETER ' "$WORK/roles.sql"; then
  echo "تنبيه: حُذفت من roles.sql سطور GRANT SET ON PARAMETER (تديرها المنصة): $(grep -c '^GRANT SET ON PARAMETER ' "$WORK/roles.sql")"
  sed -i '/^GRANT SET ON PARAMETER /d' "$WORK/roles.sql"
fi
# 2) جداول ميزات Storage لا نستخدمها ولا يملك postgres الكتابة عليها: تُتخطى كتلة COPY **إن كانت فارغة فقط**
SKIP_EMPTY_COPY="${SKIP_EMPTY_COPY:-storage.buckets_vectors storage.vector_indexes}"
awk -v tables="$SKIP_EMPTY_COPY" '
  BEGIN { n = split(tables, t, " "); for (i = 1; i <= n; i++) { split(t[i], p, "."); skip["COPY \"" p[1] "\".\"" p[2] "\" "] = 1 } }
  pending { if ($0 == "\\.") { pending = 0; next } print "رفض: جدول مُتخطى فيه بيانات: " last > "/dev/stderr"; exit 3 }
  { for (k in skip) if (index($0, k) == 1) { pending = 1; last = $0; print "تنبيه: تُخطيت كتلة COPY فارغة: " substr(k, 6) > "/dev/stderr"; next } print }
' "$WORK/data.sql" > "$WORK/data.clean.sql"
mv "$WORK/data.clean.sql" "$WORK/data.sql"

# --- بناء سكربت الاستعادة ---
{
  cat "$WORK/roles.sql"
  if [ "$SCHEMA_FROM" = "migrations" ]; then
    for m in "${MIGRATIONS[@]}"; do cat "$m"; echo; done
    # تسجيل الـ migrations كمطبَّقة حتى لا يعيد `supabase db push` تطبيقها لاحقاً
    echo "do \$reg\$ begin if to_regclass('supabase_migrations.schema_migrations') is not null then"
    for m in "${MIGRATIONS[@]}"; do
      b="$(basename "$m" .sql)"
      echo "  insert into supabase_migrations.schema_migrations (version, name) values ('${b%%_*}', '${b#*_}') on conflict do nothing;"
    done
    echo "end if; end \$reg\$;"
    echo "SET session_replication_role = replica;"
    # جداول تملؤها migrations ببيانات أولية (كتالوج الصلاحيات، ورأس سلسلة التدقيق): تُستبدل ببيانات النسخة
    SEEDED_TABLES="${SEEDED_TABLES:-public.user_permission_grants, public.role_permissions, public.permissions, audit.chain_head}"
    echo "TRUNCATE $SEEDED_TABLES;"
  else
    cat "$WORK/schema.sql"
    echo "SET session_replication_role = replica;"
  fi
  cat "$WORK/data.sql"
} > "$WORK/restore.sql"

if [ "$DRY" = "--dry-run" ]; then
  echo "تشغيل تجريبي: كل الأخطاء ستُعرض (لا معاملة واحدة). المخطط من: $SCHEMA_FROM"
  run_psql -v ON_ERROR_STOP=0 -q 2> "$WORK/dryrun.err" > /dev/null < "$WORK/restore.sql" || true
  grep -E "ERROR|FATAL" "$WORK/dryrun.err" | sort | uniq -c | sort -rn | head -30 || true
  echo "عدد الأخطاء: $(grep -cE 'ERROR|FATAL' "$WORK/dryrun.err" || true)"
  exit 0
fi

# النهائي: معاملة واحدة، يتوقف عند أول خطأ
run_psql --single-transaction -v ON_ERROR_STOP=1 -q > /dev/null < "$WORK/restore.sql"
echo "اكتملت الاستعادة (المخطط من: $SCHEMA_FROM). النسخة أُخذت: $(tr -d '\r\n' < "$WORK/taken_at.txt")"
echo "الخطوة التالية: node scripts/restore-verify.mjs (وبعدها reapply_erasures عند وجود دفتر محو)"
if [ -n "${EXPECTED_DIR:-}" ]; then mkdir -p "$EXPECTED_DIR" && cp "$WORK/catalog.json" "$WORK/rows.json" "$EXPECTED_DIR/"; fi
