#!/usr/bin/env python3
"""مصغّرات أول صفحة لكل كتاب في libraries.json (بند «الخيار أ»).

لكل كتاب له رابط: يُنزَّل، تُصوَّر صفحته الأولى بعرض ٣٦٠ بكسل، تُحوَّل WebP،
وتُسمّى باسم الكتاب من الكتالوج. لا يُعدَّل الكتالوج هنا؛ التحديث خطوة منفصلة
حتى تُراجع المصغّرات أولاً.

    python3 tools/make_thumbs.py libraries.json out_dir [--limit N]
"""
import json, os, subprocess, sys, tempfile, time

def first_page(pdf, out_png, width=360):
    subprocess.run(['pdftoppm', '-f', '1', '-l', '1', '-scale-to-x', str(width),
                    '-scale-to-y', '-1', '-png', '-singlefile', pdf, out_png[:-4]],
                   check=True, timeout=120)

def to_webp(png, out_webp):
    from PIL import Image
    Image.open(png).convert('RGB').save(out_webp, 'WEBP', quality=82, method=6)

def main():
    src, outdir = sys.argv[1], sys.argv[2]
    limit = int(sys.argv[sys.argv.index('--limit') + 1]) if '--limit' in sys.argv else 10**9
    os.makedirs(outdir, exist_ok=True)
    d = json.load(open(src, encoding='utf-8'))
    books = [b for L in d['libraries'] for b in L.get('books', []) if str(b.get('link', '')).startswith('http')]
    done = 0
    t0 = time.time()
    for b in books[:limit]:
        link = b['link']
        name = link.split('/')[-1].rsplit('.', 1)[0]
        out = os.path.join(outdir, name + '.webp')
        if os.path.exists(out):
            continue
        with tempfile.TemporaryDirectory() as td:
            pdf = os.path.join(td, 'f.pdf')
            r = subprocess.run(['curl', '-sL', '--max-time', '180', '-o', pdf, link])
            if r.returncode != 0 or not os.path.exists(pdf) or os.path.getsize(pdf) < 1000:
                print('SKIP', name, 'download'); continue
            if open(pdf, 'rb').read(4) != b'%PDF':
                print('SKIP', name, 'not-pdf'); continue
            png = os.path.join(td, 'p.png')
            try:
                first_page(pdf, png)
                to_webp(png, out)
                done += 1
                print('OK', name, os.path.getsize(out) // 1024, 'k', round(time.time() - t0, 1), 's')
            except Exception as e:
                print('SKIP', name, 'render', str(e)[:60])
    print('done', done, 'in', round(time.time() - t0, 1), 's')

if __name__ == '__main__':
    main()
