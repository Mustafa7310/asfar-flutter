#!/usr/bin/env bash
set -euo pipefail
RUN=tools/audio_ot_run.json
if [ -z "${BOOKS:-}" ]; then BOOKS=$(jq -r '.books // "all"' "$RUN"); fi
PUBLISH=$(jq -r '.publish // false' "$RUN")
export BOOKS
echo "books=$BOOKS publish=$PUBLISH"
if [ "$BOOKS" = "PROBE_CATALOG" ]; then python3 tools/audio_catalog_build.py && cp /tmp/audio_catalog.json /tmp/out_audio_catalog.json && echo CATALOG_OK; exit 0; fi
if [ "$BOOKS" = "PROBE_HOTLINK" ]; then bash tools/audio_hotlink_probe.sh; exit 0; fi
if [ "$BOOKS" = "PROBE_GN" ]; then bash tools/audio_probe.sh tools/gn_ids.json; exit 0; fi
bash tools/audio_ot_build.sh
if [ "$PUBLISH" = "true" ]; then
  : "${GH_TOKEN:?GH_TOKEN مطلوب للنشر}"
  bash tools/audio_ot_publish.sh
else
  echo "بلا نشر: هذه تجربة."
fi
