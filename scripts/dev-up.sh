#!/usr/bin/env bash
# يشغّل بيئة التطوير كاملة بأمر واحد على ويندوز + Podman (docs/ops/local-dev.md):
#   آلة Podman ← جسر المنافذ ← Supabase ← ملف البيئة ← خادم الويب على http://localhost:3100
# آمن للتكرار: ما كان شغّالاً يُترك كما هو.   bash scripts/dev-up.sh        (الويب يعمل في هذه النافذة، Ctrl+C يوقفه)
set -euo pipefail
export MSYS_NO_PATHCONV=1
export DOCKER_HOST="${DOCKER_HOST:-npipe:////./pipe/docker_engine}"
cd "$(dirname "$0")/.."

MACHINE="${PODMAN_MACHINE:-sufraa}"
WEB_PORT="${WEB_PORT:-3100}"
SUPABASE="${SUPABASE_CMD:-npx --yes supabase@latest}"
say() { printf '\n== %s\n' "$*"; }

say "1/4 آلة Podman ($MACHINE)"
if podman machine list --format '{{.Name}} {{.Running}}' | tr -d '*' | grep -q "^$MACHINE true"; then
  echo "تعمل"
else
  # WSL يشغّل آلة واحدة في كل مرة: نوقف أي آلة أخرى شغّالة أولاً
  for other in $(podman machine list --format '{{.Name}} {{.Running}}' | tr -d '*' | awk '$2=="true"{print $1}'); do
    echo "إيقاف الآلة $other (WSL يشغّل آلة واحدة)"; podman machine stop "$other" >/dev/null
  done
  podman machine start "$MACHINE" >/dev/null
  echo "بدأت"
fi

say "2/4 جسر المنافذ (127.0.0.1 ← [::1])"
if node -e 'const s=require("net").connect(54321,"127.0.0.1");s.on("connect",()=>process.exit(0));s.on("error",()=>process.exit(1));setTimeout(()=>process.exit(1),1500)' 2>/dev/null; then
  echo "المنفذ 54321 يستجيب"
else
  mkdir -p .dev
  nohup node scripts/loopback-bridge.mjs > .dev/bridge.log 2>&1 &
  echo $! > .dev/bridge.pid
  sleep 1
  echo "بدأ الجسر (PID $(cat .dev/bridge.pid))"
fi

say "3/4 Supabase"
$SUPABASE start 2>&1 | grep -E "Error|error|Started|already running" | head -3 || true
status="$($SUPABASE status -o env)"
get() { printf '%s\n' "$status" | sed -n "s/^$1=\"\{0,1\}\([^\"]*\)\"\{0,1\}$/\1/p" | head -1; }
API_URL="$(get API_URL)"; ANON="$(get ANON_KEY)"; SERVICE="$(get SERVICE_ROLE_KEY)"
[ -n "$API_URL" ] && [ -n "$ANON" ] && [ -n "$SERVICE" ] || { echo "تعذر قراءة حالة Supabase" >&2; exit 1; }
cat > apps/web/.env.local <<EOF
# مولَّد بـ scripts/dev-up.sh من مفاتيح التطوير المحلية (خارج git)
NEXT_PUBLIC_SUPABASE_URL=$API_URL
NEXT_PUBLIC_SUPABASE_ANON_KEY=$ANON
NEXT_PUBLIC_ACADEMY_DOMAIN=academy.local
SUPABASE_SERVICE_ROLE_KEY=$SERVICE
EOF
echo "API: $API_URL   Studio (قاعدة البيانات): http://127.0.0.1:54323"

say "4/4 الويب على http://localhost:$WEB_PORT"
if curl -fs "http://127.0.0.1:$WEB_PORT/login" >/dev/null 2>&1; then
  echo "الويب يعمل بالفعل على المنفذ $WEB_PORT"
else
  exec node apps/web/node_modules/next/dist/bin/next dev apps/web -p "$WEB_PORT"
fi
