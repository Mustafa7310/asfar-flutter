#!/usr/bin/env bash
# تنزيل صوت العهد القديم من Open.Bible وتحويله إلى MP3 أحادي القناة 64 kbps،
# ثم بناء فهرس asfar.audio.bible/1 بنفس هيئة إصدار audio-nt-v1.
# المصدر: Biblica® Open New Arabic Version 2012 (حقوق التسجيل Davar) — CC BY-SA 4.0.
set -euo pipefail

: "${BOOKS:=all}"
IDS=tools/audio_ot_ids.json
OUT=${OUT:-$PWD/out-audio}
WORK=${WORK:-$PWD/work-audio}
mkdir -p "$OUT" "$WORK"

if [ "$BOOKS" = "all" ]; then BOOKS=$(jq -r 'keys_unsorted|join(" ")' "$IDS"); fi
echo "الأسفار: $BOOKS"

declare -A CANON=( [GEN]=50 [EXO]=40 [LEV]=27 [NUM]=36 [DEU]=34 [JOS]=24 [JDG]=21 [RUT]=4
  [1SA]=31 [2SA]=24 [1KI]=22 [2KI]=25 [1CH]=29 [2CH]=36 [EZR]=10 [NEH]=13 [EST]=10 [JOB]=42
  [PSA]=150 [PRO]=31 [ECC]=12 [SNG]=8 [ISA]=66 [JER]=52 [LAM]=5 [EZK]=48 [DAN]=12 [HOS]=14
  [JOL]=3 [AMO]=9 [OBA]=1 [JON]=4 [MIC]=7 [NAM]=3 [HAB]=3 [ZEP]=3 [HAG]=2 [ZEC]=14 [MAL]=4 )

warn=0
for code in $BOOKS; do
  id=$(jq -r --arg c "$code" '.[$c] // empty' "$IDS")
  if [ -z "$id" ]; then echo "::error::لا معرّف للسفر $code"; exit 1; fi
  echo "== $code ($id)"
  zip="$WORK/$code.zip"
  UA='Mozilla/5.0 (Linux; Android 14; SM-S918B) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36'
  curl -fsSL --retry 2 --retry-delay 5 --max-time 600 -A "$UA" \
    -H 'accept: */*' -H 'accept-language: ar,en;q=0.8' -H 'referer: https://open.bible/' \
    -o "$zip" "https://api.open.bible/artifactContent/$id"
  echo "  الحجم: $(stat -c %s "$zip") بايت"
  rm -rf "$WORK/$code"; mkdir -p "$WORK/$code"
  unzip -q -o "$zip" -d "$WORK/$code"
  mapfile -t files < <(find "$WORK/$code" -type f -iname '*.mp3' | sort -V)
  n=${#files[@]}
  echo "  مقاطع: $n"
  printf '  أول ثلاثة: %s\n' "${files[@]:0:3}"
  if [ "$n" -ne "${CANON[$code]:-0}" ]; then
    echo "::warning::$code فيه $n مقطعًا والمتوقع ${CANON[$code]:-?} — يُراجع قبل النشر"
    warn=$((warn+1))
  fi
  : > "$OUT/$code.tsv"
  i=0
  for f in "${files[@]}"; do
    i=$((i+1))
    dst="$OUT/$code-$(printf %03d "$i").mp3"
    ffmpeg -hide_banner -loglevel error -y -i "$f" -ac 1 -b:a 64k -map_metadata -1 -write_xing 1 "$dst"
    dur=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$dst")
    bytes=$(stat -c %s "$dst")
    printf '%s\t%s\t%s\n' "$i" "$dur" "$bytes" >> "$OUT/$code.tsv"
  done
  echo "  تم: $(ls "$OUT/$code"-*.mp3 | wc -l) ملفًا، $(du -sh "$OUT/$code"-*.mp3 | awk '{s+=$1} END {print s" تقريبًا"}')"
done

python3 - "$OUT" "$BOOKS" <<'PY'
import json, os, sys
out, books = sys.argv[1], sys.argv[2].split()
BASE = os.environ.get('ASSET_BASE', 'https://github.com/Mustafa7310/asfar-flutter/releases/download/audio-ot-v1')
rows = []
total = 0
for code in books:
    p = os.path.join(out, f'{code}.tsv')
    if not os.path.exists(p):
        continue
    chs = []
    for line in open(p, encoding='utf-8'):
        n, dur, b = line.strip().split('\t')
        chs.append({'chapter': int(n), 'url': f'{BASE}/{code}-{int(n):03d}.mp3',
                    'duration': round(float(dur), 2), 'bytes': int(b)})
        total += int(b)
    if chs:
        rows.append({'book': code, 'chapters': chs})
doc = {
    'schema': 'asfar.audio.bible/1',
    'translation': 'Biblica® Open New Arabic Version 2012 — نسخة صوتية',
    'attribution': {
        'publisher': 'Biblica',
        'rights_holder': 'Davar Audio Bibles',
        'license': 'CC BY-SA 4.0',
        'license_url': 'https://creativecommons.org/licenses/by-sa/4.0/',
        'source_url': 'https://open.bible/bibles/biblica-open-new-arabic-version-audio-version',
        'modified': True,
        'modification': 'حُوّل إلى 64 kbps أحادي القناة، والمقاطع ليست ملف الناشر الأصلي',
    },
    'books': rows,
}
json.dump(doc, open(os.path.join(out, 'index-ot.json'), 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
print('فهرس العهد القديم:', len(rows), 'سفرًا،', sum(len(r['chapters']) for r in rows), 'إصحاحًا،', round(total/1e6, 1), 'ميجابايت')
PY

echo "تحذيرات عدد المقاطع: $warn"
