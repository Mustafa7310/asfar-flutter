#!/usr/bin/env bash
# اختبار السماح بالربط المباشر لأصول Open.Bible من عميل تطبيق (بلا ترويسات متصفح).
set -uo pipefail
A=('a982de1b-d0d5-4365-9d48-fb11e0e08969' '306ef722-9157-46d4-8381-a381b1a93baf')
for id in "${A[@]}"; do
  url="https://api.open.bible/artifactContent/$id"
  echo "== $id"
  # 1) عميل تطبيق: Dart/Flutter UA، بلا referer ولا ترويسات متصفح
  code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 40 -r 0-1023 -A 'Dart/3.5 (dart:io)' "$url" || echo ERR)
  echo "  dart-ua range: $code"
  # 2) بلا أي UA
  code2=$(curl -s -o /dev/null -w '%{http_code}' --max-time 40 -r 0-1023 -H 'User-Agent:' "$url" || echo ERR)
  echo "  no-ua range: $code2"
  # 3) ترويسات متصفح (المرجع الذي نجح سابقًا)
  code3=$(curl -s -o /dev/null -w '%{http_code}' --max-time 40 -r 0-1023 \
    -A 'Mozilla/5.0 (Linux; Android 14; SM-S918B) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36' \
    -H 'referer: https://open.bible/' -H 'accept: */*' "$url" || echo ERR)
  echo "  browser-ua range: $code3"
  # 4) ترويسات CORS للتحقق من إمكانية البث من الويب
  curl -sI --max-time 40 -r 0-1023 -A 'Dart/3.5 (dart:io)' -H 'Origin: https://asfar.app' "$url" | awk 'BEGIN{IGNORECASE=1} /^HTTP|^access-control|^content-range|^content-type|^cf-/ {print "  "$0}' | tr -d '\r'
done
