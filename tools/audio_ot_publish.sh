#!/usr/bin/env bash
# نشر إصدار audio-ot-v1: ملفات الإصحاحات + index.json الجامع (العهد القديم والجديد).
set -euo pipefail
: "${GH_TOKEN:?}"
OUT=${OUT:-$PWD/out-audio}
REPO=Mustafa7310/asfar-flutter
TAG=audio-ot-v1

if ! gh release view "$TAG" -R "$REPO" >/dev/null 2>&1; then
  gh release create "$TAG" -R "$REPO" --title "Asfar Arabic Old Testament chapter audio" \
    --notes "صوت العهد القديم: Biblica® Open New Arabic Version 2012 — حقوق التسجيل Biblica وDavar Partners International — رخصة CC BY-SA 4.0. حُوّل إلى MP3 بجودة 64 kbps أحادي القناة، فالمقاطع ليست ملف الناشر الأصلي. المصدر: https://open.bible/bibles/biblica-open-new-arabic-version-audio-version"
fi

# index.json الجامع: العهد الجديد من إصداره + العهد القديم من هذا الإصدار
curl -fsSL -o /tmp/index-nt.json "https://github.com/$REPO/releases/download/audio-nt-v1/index.json"
python3 - /tmp/index-nt.json "$OUT/index-ot.json" "$OUT/index.json" <<'PY'
import json, sys
nt = json.load(open(sys.argv[1], encoding='utf-8'))
ot = json.load(open(sys.argv[2], encoding='utf-8'))
order = ['GEN','EXO','LEV','NUM','DEU','JOS','JDG','RUT','1SA','2SA','1KI','2KI','1CH','2CH','EZR','NEH','EST','JOB','PSA','PRO','ECC','SNG','ISA','JER','LAM','EZK','DAN','HOS','JOL','AMO','OBA','JON','MIC','NAM','HAB','ZEP','HAG','ZEC','MAL','MAT','MRK','LUK','JHN','ACT','ROM','1CO','2CO','GAL','EPH','PHP','COL','1TH','2TH','1TI','2TI','TIT','PHM','HEB','JAS','1PE','2PE','1JN','2JN','3JN','JUD','REV']
books = {b['book']: b for b in ot['books']}
for b in nt['books']:
    books.setdefault(b['book'], b)
merged = dict(ot)
merged['books'] = [books[c] for c in order if c in books] + [b for c, b in books.items() if c not in order]
json.dump(merged, open(sys.argv[3], 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
print('index.json:', len(merged['books']), 'سفرًا،', sum(len(b['chapters']) for b in merged['books']), 'إصحاحًا')
PY

# رفع الملفات على دفعات (حدّ وسائط سطر الأوامر)
ls "$OUT"/*.mp3 | sort > /tmp/files.txt
echo "ملفات للرفع: $(wc -l < /tmp/files.txt)"
split -l 100 /tmp/files.txt /tmp/batch-
for b in /tmp/batch-*; do
  echo "دفعة: $(wc -l < "$b")"
  xargs -a "$b" gh release upload "$TAG" -R "$REPO" --clobber
done
gh release upload "$TAG" -R "$REPO" --clobber "$OUT/index.json" "$OUT/index-ot.json"
echo "تم النشر: https://github.com/$REPO/releases/tag/$TAG"
