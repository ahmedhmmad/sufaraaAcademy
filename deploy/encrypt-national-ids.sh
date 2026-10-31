#!/usr/bin/env bash
# يشغّل scripts/encrypt-national-ids.mjs على الخادم بأسراره (app.env للاتصال، و pii.env للمفتاح). كـ root من مجلد deploy:
#   bash encrypt-national-ids.sh            عرض فقط
#   bash encrypt-national-ids.sh --apply    التحويل
set -euo pipefail
cd "$(dirname "$0")"
set -a; . /opt/sufraa/app.env; . /etc/sufaraa/pii.env; set +a
exec node ../scripts/encrypt-national-ids.mjs "$@"
