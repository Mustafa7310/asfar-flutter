#!/usr/bin/env python3
"""يبني كتالوج تسجيلات Open.Bible المرخّصة: اللغة، الترجمة، الرخصة، وأصول الصوت لكل سفر."""
import json, re, sys, time, urllib.request, urllib.error

UA = ('Mozilla/5.0 (Linux; Android 14; SM-S918B) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36')
BASE = 'https://open.bible'
LICENCES = ['CC-BY-SA', 'CC-BY', 'PD']
GUID = re.compile(r'[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}')

def get(path):
    req = urllib.request.Request(BASE + path, headers={
        'User-Agent': UA, 'referer': BASE + '/', 'accept': 'text/html,*/*',
        'x-nextjs-data': '1'})
    with urllib.request.urlopen(req, timeout=60) as r:
        return r.read().decode('utf-8', 'ignore')

def unesc(t):
    return t.replace('\\"', '"').replace('\\\\', '\\')

def slugs_for(lic):
    out, page = [], 0
    while page < 40:
        try:
            t = unesc(get(f'/bibles?bibleType=audio&license={lic}&page={page}'))
        except Exception as e:
            print('list fail', lic, page, e, file=sys.stderr); break
        found = [m for m in re.findall(r'/bibles/([a-z0-9][a-z0-9-]{2,})', t)
                 if m not in ('bibles',)]
        new = [s for s in dict.fromkeys(found) if s not in out]
        if not new:
            break
        out.extend(new)
        page += 1
        time.sleep(0.2)
    return out

def entry(slug):
    t = unesc(get('/bibles/' + slug))
    def one(pat, default=''):
        m = re.search(pat, t)
        return m.group(1) if m else default
    lang = one(r'"language":"([^"]+)"')
    code = one(r'"languageCode":"([^"]+)"')
    country = one(r'"country":"([^"]+)"')
    scope = one(r'"scope":"([^"]+)"')
    prov = one(r'Provided by: ", ?"([^"]+)"')
    if not prov:
        prov = one(r'"providerName":"([^"]+)"')
    lics = re.findall(r'"licenseType":"([A-Z_]+)"', t)
    arts = []
    for m in re.finditer(r'"id":"(' + GUID.pattern + r')","format":"([^"]+)","medium":"([^"]+)",'
                         r'"fileName":"([^"]+)","fileSize":(\d+)', t):
        gid, fmt, med, fn, size = m.groups()
        arts.append({'id': gid, 'format': fmt, 'medium': med, 'file': fn, 'bytes': int(size)})
    seen, uniq = set(), []
    for a in arts:
        if a['id'] in seen: continue
        seen.add(a['id']); uniq.append(a)
    audio = [a for a in uniq if a['format'] in ('MP3', 'WAV', 'M4A', 'OGG')]
    return {
        'slug': slug, 'language': lang, 'languageCode': code, 'country': country,
        'scope': scope, 'provider': prov,
        'licenses': sorted({l.replace('_', '-') for l in lics}),
        'artifacts': audio,
        'audioBytes': sum(a['bytes'] for a in audio),
        'books': sorted({re.sub(r'-rev\d+-', '-', a['file']).rsplit('-', 1)[-1].replace('.zip', '')
                         for a in audio}) if audio else [],
    }

def main():
    out = {'schema': 'asfar.audio-catalog/1', 'generated': time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime()),
           'source': 'https://open.bible', 'entries': [], 'failed': []}
    for lic in LICENCES:
        sl = slugs_for(lic)
        print(f'{lic}: {len(sl)} slugs', file=sys.stderr)
        for s in sl:
            if any(e['slug'] == s for e in out['entries']):
                continue
            try:
                e = entry(s)
                e['catalogLicense'] = lic
                out['entries'].append(e)
            except Exception as ex:
                out['failed'].append({'slug': s, 'error': str(ex)[:120]})
            time.sleep(0.15)
    with open('/tmp/audio_catalog.json', 'w') as f:
        json.dump(out, f, ensure_ascii=False)
    tot = sum(e['audioBytes'] for e in out['entries'])
    print(f"entries={len(out['entries'])} failed={len(out['failed'])} bytes={tot} ({tot/1073741824:.1f} GiB)")

if __name__ == '__main__':
    main()
