#!/usr/bin/env bash
# تجهيز الخادم (يعمل مرة، ويمكن إعادته بأمان). يُشغَّل على الخادم كمستخدم root:
#   bash provision.sh <PUBLIC_URL>        مثال: bash provision.sh https://app.141.147.106.208.sslip.io
# الأسرار تُولَّد هنا وتُحفظ في /opt/sufraa/stack/.env (صلاحية 600) ولا تُطبع.
set -euo pipefail

PUBLIC_URL="${1:?الاستخدام: provision.sh https://app.<النطاق>}"
ROOT=/opt/sufraa
STACK=$ROOT/stack
SRC="$(cd "$(dirname "$0")" && pwd)"

[ "$(id -u)" = 0 ] || { echo "شغّله كمستخدم root"; exit 1; }

# ---------------------------------------------------------------- 1) الحزم: Docker و Node و أدوات
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq curl ca-certificates openssl rsync git >/dev/null
if ! command -v docker >/dev/null; then
  apt-get install -y -qq docker.io docker-compose-v2 >/dev/null 2>&1 || { curl -fsSL https://get.docker.com | sh; }
fi
systemctl enable --now docker
docker compose version >/dev/null

if ! command -v node >/dev/null || [ "$(node -p 'process.versions.node.split(".")[0]')" -lt 20 ]; then
  curl -fsSL https://deb.nodesource.com/setup_22.x | bash - >/dev/null
  apt-get install -y -qq nodejs >/dev/null
fi
corepack enable >/dev/null 2>&1 || true

id sufraa >/dev/null 2>&1 || useradd --system --create-home --home-dir "$ROOT" --shell /usr/sbin/nologin sufraa
mkdir -p "$STACK" "$ROOT/releases"
chown sufraa:sufraa "$ROOT" "$ROOT/releases"

# ---------------------------------------------------------------- 2) الأسرار (مرة واحدة)
b64url() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }
jwt() { # role
  local header payload sig now exp
  now=$(date +%s); exp=$((now + 10 * 365 * 24 * 3600))
  header=$(printf '{"alg":"HS256","typ":"JWT"}' | b64url)
  payload=$(printf '{"role":"%s","iss":"supabase","iat":%s,"exp":%s}' "$1" "$now" "$exp" | b64url)
  sig=$(printf '%s.%s' "$header" "$payload" | openssl dgst -sha256 -hmac "$JWT_SECRET" -binary | b64url)
  printf '%s.%s.%s' "$header" "$payload" "$sig"
}

if [ ! -f "$STACK/.env" ]; then
  POSTGRES_PASSWORD=$(openssl rand -hex 24)
  JWT_SECRET=$(openssl rand -hex 32)
  ANON_KEY=$(jwt anon)
  SERVICE_ROLE_KEY=$(jwt service_role)
  umask 077
  cat > "$STACK/.env" <<ENV
POSTGRES_PASSWORD=$POSTGRES_PASSWORD
JWT_SECRET=$JWT_SECRET
ANON_KEY=$ANON_KEY
SERVICE_ROLE_KEY=$SERVICE_ROLE_KEY
PUBLIC_URL=$PUBLIC_URL
ENV
  echo "ولِّدت الأسرار في $STACK/.env"
else
  # تغيير النطاق لاحقاً: يُحدَّث العنوان العام فقط
  sed -i "s#^PUBLIC_URL=.*#PUBLIC_URL=$PUBLIC_URL#" "$STACK/.env"
  echo "الأسرار موجودة: لم تُمسّ"
fi
# 6-2 (D97): أسرار Realtime تُضاف مرة واحدة (والحزم القائمة تحصل عليها هنا)
grep -q '^REALTIME_DB_ENC_KEY=' "$STACK/.env" || echo "REALTIME_DB_ENC_KEY=$(openssl rand -hex 8)" >> "$STACK/.env"
grep -q '^REALTIME_SECRET_KEY_BASE=' "$STACK/.env" || echo "REALTIME_SECRET_KEY_BASE=$(openssl rand -hex 32)" >> "$STACK/.env"
chmod 600 "$STACK/.env"

cp "$SRC/docker-compose.yml" "$SRC/gateway.conf" "$STACK/"
cd "$STACK"

# ---------------------------------------------------------------- 3) قاعدة البيانات و Auth أولاً (Auth ينشئ مخططه)
set -a; . "$STACK/.env"; set +a
docker compose up -d db
echo "انتظار قاعدة البيانات..."
for i in $(seq 1 60); do
  [ "$(docker inspect -f '{{.State.Health.Status}}' sufraa-db-1 2>/dev/null)" = healthy ] && break
  sleep 3
done
# صورة supabase/postgres تنشئ الأدوار بلا كلمات مرور: نضبطها من سرّ الحزمة (لخدمات Auth و PostgREST)
docker compose exec -T db psql -U supabase_admin -d postgres -v ON_ERROR_STOP=1 -q -c "alter role authenticator with password '$POSTGRES_PASSWORD'; alter role supabase_auth_admin with password '$POSTGRES_PASSWORD';" >/dev/null
docker compose up -d auth
echo "انتظار Auth..."
for i in $(seq 1 60); do
  [ "$(docker inspect -f '{{.State.Health.Status}}' sufraa-auth-1 2>/dev/null)" = healthy ] && break
  sleep 3
done
[ "$(docker inspect -f '{{.State.Health.Status}}' sufraa-auth-1)" = healthy ] || { docker compose logs --tail 40 auth; echo "Auth لم يصحّ"; exit 1; }

# ---------------------------------------------------------------- 4) migrations (مرتبة، مرة لكل ملف، مسجّلة كما يفعل CLI)
psqlc() { docker compose exec -T db psql -U postgres -v ON_ERROR_STOP=1 "$@"; }
psqlc -q -c "create schema if not exists supabase_migrations; create table if not exists supabase_migrations.schema_migrations (version text primary key, statements text[], name text);" >/dev/null
MIG="${MIGRATIONS_DIR:-$SRC/../supabase/migrations}"
applied=0
for f in $(ls "$MIG"/*.sql | sort); do
  base=$(basename "$f" .sql); version=${base%%_*}; name=${base#*_}
  if [ "$(psqlc -tA -c "select 1 from supabase_migrations.schema_migrations where version = '$version'")" = 1 ]; then continue; fi
  echo "تطبيق $base"
  docker compose exec -T db psql -U postgres -v ON_ERROR_STOP=1 -1 < "$f" >/dev/null
  psqlc -q -c "insert into supabase_migrations.schema_migrations (version, name) values ('$version', '$name')" >/dev/null
  applied=$((applied + 1))
done
echo "طُبِّقت $applied migration جديدة"

# ---------------------------------------------------------------- 5) PostgREST والبوابة (بعد وجود مخطط ref)
docker compose exec -T db psql -U supabase_admin -d postgres -v ON_ERROR_STOP=1 -q -c "create schema if not exists _realtime; alter schema _realtime owner to supabase_admin;" >/dev/null
docker compose up -d rest realtime
docker compose up -d --force-recreate gateway
sleep 4
curl -fsS http://127.0.0.1:8000/health >/dev/null && echo "البوابة تعمل"
curl -fsS -o /dev/null -w "Auth health: %{http_code}\n" http://127.0.0.1:9999/health

# ---------------------------------------------------------------- 6) خدمة الويب (systemd)
cat > /etc/systemd/system/sufraa-web.service <<UNIT
[Unit]
Description=Sufraa web (Next.js)
After=network.target docker.service

[Service]
User=sufraa
Group=sufraa
WorkingDirectory=$ROOT/current/app
EnvironmentFile=$ROOT/app.env
Environment=NODE_ENV=production PORT=3000 HOSTNAME=127.0.0.1
ExecStart=/usr/bin/node server.js
Restart=always
RestartSec=3
NoNewPrivileges=true
ProtectSystem=full

[Install]
WantedBy=multi-user.target
UNIT
systemctl daemon-reload
systemctl enable sufraa-web >/dev/null 2>&1

# ---------------------------------------------------------------- 7) ملف بيئة التطبيق (من أسرار الحزمة)
# ملفات الأرشيف (المحاضر والتعاميم والخطط): مجلد دائم خارج الإصدارات، ويدخل في النسخ الاحتياطي
mkdir -p "$ROOT/data/archive" "$ROOT/data/certificates" "$ROOT/data/signatures" "$ROOT/data/purge-snapshots"
chown -R sufraa:sufraa "$ROOT/data"
chmod 750 "$ROOT/data" "$ROOT/data/archive"
# الشهادات (D91): الملفات الصادرة، وصور التوقيعات بأضيق صلاحية (لا يقدّمها أي مسار)
chmod 700 "$ROOT/data/certificates" "$ROOT/data/signatures" "$ROOT/data/purge-snapshots"

set -a; . "$STACK/.env"; set +a
umask 077
cat > "$ROOT/app.env" <<ENV
NEXT_PUBLIC_SUPABASE_URL=$PUBLIC_URL
NEXT_PUBLIC_SUPABASE_ANON_KEY=$ANON_KEY
NEXT_PUBLIC_ACADEMY_DOMAIN=academy.local
SUPABASE_SERVICE_ROLE_KEY=$SERVICE_ROLE_KEY
SUPABASE_INTERNAL_URL=http://127.0.0.1:8000
ARCHIVE_DIR=$ROOT/data/archive
PUBLIC_APP_URL=$PUBLIC_URL
CERT_DIR=$ROOT/data/certificates
SIGNATURE_DIR=$ROOT/data/signatures
PURGE_DIR=$ROOT/data/purge-snapshots
PLAYWRIGHT_BROWSERS_PATH=$ROOT/browsers
ENV
chown sufraa:sufraa "$ROOT/app.env"; chmod 600 "$ROOT/app.env"
echo "تم التجهيز. الخطوة التالية: release.sh لنشر الكود."
