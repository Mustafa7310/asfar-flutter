#!/usr/bin/env bash
set -euo pipefail
RUN=tools/audio_ot_run.json
if [ -z "${BOOKS:-}" ]; then BOOKS=$(jq -r '.books // "all"' "$RUN"); fi
PUBLISH=$(jq -r '.publish // false' "$RUN")
export BOOKS
echo "books=$BOOKS publish=$PUBLISH"
if [ "$BOOKS" = "PROBE_CATALOG" ]; then
  python3 tools/audio_catalog_build.py || exit 1
  python3 - <<'PYEOF'
import base64, json, os, urllib.request
tok = os.environ['GH_TOKEN']
path = '/tmp/audio_catalog.json'
raw = open(path, 'rb').read()
api = 'https://api.github.com/repos/Mustafa7310/asfar-flutter/contents/audio_catalog.json'
def call(url, method='GET', body=None):
    req = urllib.request.Request(url, method=method, data=body,
        headers={'Authorization': 'token ' + tok, 'Accept': 'application/vnd.github+json',
                 'Content-Type': 'application/json', 'User-Agent': 'asfar-audio'})
    try:
        with urllib.request.urlopen(req, timeout=120) as r:
            return r.status, json.loads(r.read() or b'{}')
    except Exception as e:
        return getattr(e, 'code', 0), {'error': str(e)}
st, cur = call(api + '?ref=packs')
payload = {'message': 'audio catalog from open.bible [skip ci]',
           'content': base64.b64encode(raw).decode(), 'branch': 'packs'}
if st == 200 and cur.get('sha'):
    payload['sha'] = cur['sha']
st2, res = call(api, 'PUT', json.dumps(payload).encode())
print('catalog push status', st2, res.get('commit', {}).get('sha', res.get('error')))
PYEOF
  echo CATALOG_OK; exit 0
fi
if [ "$BOOKS" = "PROBE_HOTLINK" ]; then bash tools/audio_hotlink_probe.sh; exit 0; fi
if [ "$BOOKS" = "PROBE_GN" ]; then bash tools/audio_probe.sh tools/gn_ids.json; exit 0; fi
bash tools/audio_ot_build.sh
if [ "$PUBLISH" = "true" ]; then
  : "${GH_TOKEN:?GH_TOKEN مطلوب للنشر}"
  bash tools/audio_ot_publish.sh
else
  echo "بلا نشر: هذه تجربة."
fi
