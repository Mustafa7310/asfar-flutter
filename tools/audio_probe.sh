#!/usr/bin/env bash
# قياس أحجام أصول تسجيل آخر بلا تنزيل: HEAD لكل سفر ثم المجموع.
set -euo pipefail
IDS=${1:-tools/gn_ids.json}
UA='Mozilla/5.0 (Linux; Android 14; SM-S918B) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36'
: > /tmp/gn_sizes.txt
for code in $(jq -r 'keys_unsorted[]' "$IDS"); do
  id=$(jq -r --arg c "$code" '.[$c]' "$IDS")
  len=$(curl -fsSI --retry 2 --max-time 60 -A "$UA" -H 'referer: https://open.bible/' \
        "https://api.open.bible/artifactContent/$id" 2>/dev/null | awk 'BEGIN{IGNORECASE=1} /^content-length:/{gsub(/\r/,"",$2); print $2}' | tail -1)
  echo "$code ${len:-0}" >> /tmp/gn_sizes.txt
done
sort -k2 -n /tmp/gn_sizes.txt | tail -5
awk '{s+=$2; n++} END {printf "المجموع: %d ملفًا، %.1f ميجابايت (%d بايت)\n", n, s/1048576, s}' /tmp/gn_sizes.txt
