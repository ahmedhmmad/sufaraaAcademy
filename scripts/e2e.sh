#!/usr/bin/env bash
# اختبار التكامل الفعلي: Supabase المحلية + خادم Next.js + Admin API بجلسات حقيقية.
# المتطلبات: `supabase start` يعمل. على Podman/WSL: DOCKER_HOST ومُرحِّل scripts/loopback-bridge.mjs (انظر docs/ops/local-dev.md).
set -euo pipefail
export MSYS_NO_PATHCONV=1
cd "$(dirname "$0")/.."

export DOCKER_HOST="${DOCKER_HOST:-npipe:////./pipe/docker_engine}"
WEB_PORT="${WEB_PORT:-3100}"

# مفاتيح التطوير المحلية (غير سرية: تُولَّد من أسرار Supabase المحلية الافتراضية)
status="$(npx --yes supabase@latest status -o env)"
get() { printf '%s\n' "$status" | sed -n "s/^$1=\"\{0,1\}\([^\"]*\)\"\{0,1\}$/\1/p" | head -1; }
API_URL="$(get API_URL)"; ANON="$(get ANON_KEY)"; SERVICE="$(get SERVICE_ROLE_KEY)"
[ -n "$API_URL" ] && [ -n "$ANON" ] && [ -n "$SERVICE" ] || { echo "تعذر قراءة مفاتيح Supabase المحلية (هل supabase start يعمل؟)"; exit 2; }

cat > apps/web/.env.local <<EOF
# مولَّد بـ scripts/e2e.sh من مفاتيح التطوير المحلية (خارج git)
NEXT_PUBLIC_SUPABASE_URL=$API_URL
NEXT_PUBLIC_SUPABASE_ANON_KEY=$ANON
NEXT_PUBLIC_ACADEMY_DOMAIN=academy.local
SUPABASE_SERVICE_ROLE_KEY=$SERVICE
EOF

# خادم الويب
node apps/web/node_modules/next/dist/bin/next dev apps/web -p "$WEB_PORT" > /tmp/sufraa-web.log 2>&1 &
WEB_PID=$!
trap 'kill $WEB_PID 2>/dev/null || true' EXIT
for _ in $(seq 1 60); do
  curl -fs "http://127.0.0.1:$WEB_PORT/login" >/dev/null 2>&1 && break
  sleep 1
done
curl -fs "http://127.0.0.1:$WEB_PORT/login" >/dev/null || { echo "الويب لم يقلع:"; tail -20 /tmp/sufraa-web.log; exit 2; }

cd apps/web
E2E_SUPABASE_URL="$API_URL" E2E_ANON_KEY="$ANON" E2E_SERVICE_KEY="$SERVICE" \
E2E_WEB_URL="http://127.0.0.1:$WEB_PORT" NEXT_PUBLIC_ACADEMY_DOMAIN=academy.local \
  npx --yes pnpm@9.15.0 exec vitest run --config vitest.e2e.config.mts "$@"
