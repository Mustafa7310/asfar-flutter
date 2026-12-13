#!/usr/bin/env bash
# قياس أحجام أصول تسجيل آخر بلا تنزيل: طلب بايت واحد لكل سفر وقراءة المجموع من Content-Range.
set -euo pipefail
IDS=${1:-tools/gn_ids.json}
UA='Mozilla/5.0 (Linux; Android 14; SM-S918B) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36'
: > /tmp/gn_sizes.txt
for code in $(jq -r 'keys_unsorted[]' "$IDS"); do
  id=$(jq -r --arg c "$code" '.[$c]' "$IDS")
  total=$(curl -sS -L -r 0-0 --retry 2 --max-time 60 -A "$UA" -H 'referer: https://open.bible/' \
        -D - -o /dev/null "https://api.open.bible/artifactContent/$id" 2>/dev/null \
        | awk 'BEGIN{IGNORECASE=1} /^content-range:/{gsub(/\r/,"",$0); n=split($0,a,"/"); print a[n]}' | tail -1)
  if [ -z "$total" ]; then
    total=$(curl -sS -L --retry 2 --max-time 60 -A "$UA" -H 'referer: https://open.bible/' \
        -D - -o /dev/null "https://api.open.bible/artifactContent/$id" 2>/dev/null \
        | awk 'BEGIN{IGNORECASE=1} /^content-length:/{gsub(/\r/,"",$2); print $2}' | tail -1)
  fi
  echo "$code ${total:-0}" >> /tmp/gn_sizes.txt
done
sort -k2 -n /tmp/gn_sizes.txt | tail -6
awk '{s+=$2; n++; if($2==0) z++} END {printf "المجموع: %d ملفًا، %.1f ميجابايت (%d بايت)، بلا حجم: %d\n", n, s/1048576, s, z+0}' /tmp/gn_sizes.txt
