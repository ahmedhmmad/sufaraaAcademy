#!/usr/bin/env bash
# D188: stage an approved SendPulse key; enable the timer after deploying the route and migration.
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo 'Run as root.'; exit 1; }

directory=/etc/sufaraa
config=$directory/sendpulse.env
header=$directory/subscription-email-cron.header
dropin=/etc/systemd/system/sufraa-web.service.d/sendpulse.conf
timer=sufaraa-subscription-email.timer

case "${1:-}" in
  --prepare)
    read -rs -p 'SendPulse API key: ' key
    printf '\n'
    [[ "$key" =~ ^sp_apikey_[A-Za-z0-9_-]{20,}$ ]] || { echo 'Invalid API key format.'; exit 1; }
    if ! printf 'header = "Authorization: Bearer %s"\n' "$key" |
      curl -4 -fsS --max-time 15 --config - https://api.sendpulse.com/smtp/emails/total |
      python3 -c 'import json, sys; sys.exit(0 if isinstance(json.load(sys.stdin).get("total"), int) else 1)'; then
      echo 'SendPulse did not accept the SMTP read-only check.'; exit 1
    fi

    install -d -m 700 "$directory"
    umask 077
    exec 9>"$directory/sendpulse-install.lock"
    flock -x 9
    if [ -e "$config" ] || [ -e "$header" ] || [ -e "$dropin" ]; then
      echo 'SendPulse configuration already exists.'; exit 1
    fi
    trap 'rm -f -- "$config" "$header" "$dropin"' EXIT
    secret=$(openssl rand -hex 32)
    printf 'SENDPULSE_API_KEY=%s\nSENDPULSE_FROM_EMAIL=no-reply@sufaraaalquran.com\nSUBSCRIPTION_EMAIL_CRON_SECRET=%s\n' "$key" "$secret" > "$config"
    printf 'x-cron-secret: %s\n' "$secret" > "$header"
    unset key secret
    install -d -m 755 "$(dirname "$dropin")"
    printf '[Service]\nEnvironmentFile=%s\n' "$config" > "$dropin"
    systemctl daemon-reload
    trap - EXIT
    echo 'SendPulse key verified and staged. Timer awaits deployment.'
    ;;
  --enable)
    [ -s "$config" ] && [ -s "$header" ] || { echo 'Stage the mail credentials first.'; exit 1; }
    endpoint=http://127.0.0.1:3000/api/v1/internal/subscription-confirmations
    code=$(curl -sS --max-time 10 -o /dev/null -w '%{http_code}' -X POST "$endpoint")
    [ "$code" = 403 ] || { echo 'Deploy the protected worker before enabling the timer.'; exit 1; }
    cd "$(dirname "$0")"
    install -m 644 sufaraa-subscription-email.service "$timer" /etc/systemd/system/
    systemctl daemon-reload
    systemctl start sufaraa-subscription-email.service
    systemctl enable --now "$timer"
    ;;
  *) echo "Usage: $0 --prepare | --enable"; exit 2 ;;
esac
