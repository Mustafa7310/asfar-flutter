#!/usr/bin/env bash
set -euo pipefail
RUN=tools/audio_ot_run.json
if [ -z "${BOOKS:-}" ]; then BOOKS=$(jq -r '.books // "all"' "$RUN"); fi
PUBLISH=$(jq -r '.publish // false' "$RUN")
export BOOKS
echo "books=$BOOKS publish=$PUBLISH"
bash tools/audio_ot_build.sh
if [ "$PUBLISH" = "true" ]; then
  : "${GH_TOKEN:?GH_TOKEN مطلوب للنشر}"
  bash tools/audio_ot_publish.sh
else
  echo "بلا نشر: هذه تجربة."
fi
