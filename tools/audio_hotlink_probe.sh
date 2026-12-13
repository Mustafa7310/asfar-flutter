#!/usr/bin/env bash
set -uo pipefail
A=('a982de1b-d0d5-4365-9d48-fb11e0e08969' '306ef722-9157-46d4-8381-a381b1a93baf')
for id in "${A[@]}"; do
  url="https://api.open.bible/artifactContent/$id"
  echo "== $id"
  curl -sSL -o /dev/null --max-time 60 -r 0-1023 -A 'Dart/3.5 (dart:io)' \
    -w '  final=%{url_effective}\n  status=%{http_code} type=%{content_type} got=%{size_download}\n' "$url"
  echo "  -- headers after redirect:"
  curl -sSLI --max-time 60 -r 0-1023 -A 'Dart/3.5 (dart:io)' -H 'Origin: https://asfar.app' "$url" \
    | awk 'BEGIN{IGNORECASE=1} /^HTTP|^access-control|^content-range|^content-length|^content-type|^location/ {print "     "$0}' | tr -d '\r'
done
