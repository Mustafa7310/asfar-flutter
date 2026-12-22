#!/usr/bin/env python3
"""يبني EPUB من كتاب HTML مضغوط (حزم «محاورة النصارى»).

البنية داخل الحزمة: مجلد واحد فيه book.html (الكتاب كاملًا، dir=rtl) وصور BMP،
وأحيانًا صفحات page-NNN.html منفصلة. نبني من book.html لأنه المجتمع الكامل،
ونقسمه عند <hr> إلى فصول، ونحوّل صور BMP إلى PNG لأن القارئ لا يفك BMP.

الاستعمال:
    python3 tools/epub_from_zip.py book-005.zip out.epub "0التحفة المقدسية"
"""
import io
import re
import sys
import zipfile
import uuid

from PIL import Image


def _sections(html: str, image_map: dict) -> list:
    """يقسم body عند <hr> ويعيد مقاطع XHTML صحيحة البنية (lxml يغلق الوسوم الناقصة)."""
    from lxml import html as LH, etree

    doc = LH.document_fromstring(html)
    body = doc.find('.//body')
    if body is None:
        body = doc
    for el in list(body.xpath('.//script|.//style|.//meta|.//link')):
        el.drop_tree()
    for img in list(body.xpath('.//img')):
        src = (img.get('src') or '').split('/')[-1].lower()
        if src in image_map:
            img.set('src', f'../img/{image_map[src]}')
        else:
            img.drop_tree()
    def xml_safe(v: str) -> str:
        return ''.join(
            c for c in v
            if (ord(c) >= 0x20 or c in '\t\n\r')
            and ord(c) not in (0x7f, 0xfffe, 0xffff)
            and not (0xd800 <= ord(c) <= 0xdfff)
        )
    for el in body.iter():
        if el.text:
            el.text = xml_safe(el.text)
        if el.tail:
            el.tail = xml_safe(el.tail)
        for k, v in list(el.attrib.items()):
            el.set(k, xml_safe(v))
    for f in list(body.xpath('.//font')):
        try:
            f.drop_tag()
        except ValueError:
            pass
    for el in body.iter():
        el.attrib.pop('background', None)

    sections, current = [], []
    for child in list(body):
        tag = child.tag.lower() if isinstance(child.tag, str) else ''
        if tag == 'hr':
            if current:
                sections.append(current)
            current = []
            continue
        current.append(child)
    if current:
        sections.append(current)

    out = []
    for nodes in sections:
        wrapper = etree.Element('div')
        for n in nodes:
            wrapper.append(n)
        xml = etree.tostring(wrapper, method='xml', encoding='unicode')
        text = re.sub(r'<[^>]+>', ' ', xml)
        if len(re.sub(r'\s+', '', text)) < 20 and '<img' not in xml:
            continue
        out.append(xml)
    return out


def build(zip_path: str, out_path: str, title: str) -> dict:
    z = zipfile.ZipFile(zip_path)
    names = z.namelist()
    book = next((n for n in names if n.lower().endswith('book.html')), None)
    if book is None:
        raise SystemExit('لا يوجد book.html في الحزمة')
    html = z.read(book).decode('utf-8', 'replace')

    folder = book.rsplit('/', 1)[0] if '/' in book else ''

    # الصور: نحوّل كل bmp إلى png
    images = {}
    for n in names:
        if not n.lower().endswith(('.bmp', '.gif', '.jpg', '.jpeg', '.png')):
            continue
        base = n.split('/')[-1]
        stem = base.rsplit('.', 1)[0]
        data = z.read(n)
        if base.lower().endswith('.bmp'):
            try:
                im = Image.open(io.BytesIO(data)).convert('RGB')
                buf = io.BytesIO()
                im.save(buf, 'PNG')
                images[base.lower()] = (f'{stem}.png', buf.getvalue())
            except Exception:
                continue
        else:
            images[base.lower()] = (base, data)

    chapters = _sections(html, images)
    if not chapters:
        raise SystemExit('لم يُستخرج أي فصل من الكتاب')

    lang = 'ar'
    uid = f'urn:uuid:{uuid.uuid5(uuid.NAMESPACE_URL, zip_path + title)}'
    files = {}
    files['mimetype'] = b'application/epub+zip'
    files['META-INF/container.xml'] = (
        '<?xml version="1.0" encoding="UTF-8"?>'
        '<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">'
        '<rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>'
        '</rootfiles></container>'
    ).encode()
    files['OEBPS/style.css'] = (
        'html,body{direction:rtl;text-align:right;font-family:"Amiri","Noto Naskh Arabic",serif;'
        'line-height:1.9;}img{max-width:100%;height:auto;}'
    ).encode()
    for i, ch in enumerate(chapters, 1):
        files[f'OEBPS/text/ch{i:03d}.xhtml'] = (
            '<?xml version="1.0" encoding="UTF-8"?>'
            f'<html xmlns="http://www.w3.org/1999/xhtml" xml:lang="{lang}" lang="{lang}" dir="rtl">'
            f'<head><title>{title} — {i}</title><link rel="stylesheet" href="../style.css"/></head>'
            f'<body>{ch}</body></html>'
        ).encode('utf-8')
    for name, (new, data) in images.items():
        files[f'OEBPS/img/{new}'] = data

    manifest = ''.join(
        f'<item id="ch{i}" href="text/ch{i:03d}.xhtml" media-type="application/xhtml+xml"/>'
        for i in range(1, len(chapters) + 1)
    )
    manifest += ''.join(
        f'<item id="img{i}" href="img/{new}" media-type="image/{new.rsplit(".",1)[-1]}"/>'
        for i, (new, _) in enumerate(sorted(images.values()), 1)
    )
    spine = ''.join(f'<itemref idref="ch{i}"/>' for i in range(1, len(chapters) + 1))
    files['OEBPS/content.opf'] = (
        '<?xml version="1.0" encoding="UTF-8"?>'
        '<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="uid" xml:lang="ar">'
        f'<metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:identifier id="uid">{uid}</dc:identifier>'
        f'<dc:title>{title}</dc:title><dc:language>{lang}</dc:language>'
        '<meta property="dcterms:modified">2026-12-22T00:00:00Z</meta></metadata>'
        f'<manifest><item id="nav" href="nav.xhtml" media-type="application/xhtml+xml"/>'
        f'<item id="css" href="style.css" media-type="text/css"/>{manifest}</manifest>'
        f'<spine page-progression-direction="rtl">{spine}</spine></package>'
    ).encode('utf-8')
    nav_items = ''.join(f'<li><a href="text/ch{i:03d}.xhtml">الفصل {i}</a></li>' for i in range(1, len(chapters) + 1))
    files['OEBPS/nav.xhtml'] = (
        '<?xml version="1.0" encoding="UTF-8"?>'
        '<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" dir="rtl" lang="ar">'
        f'<head><title>{title}</title></head><body><nav epub:type="toc"><h1>{title}</h1><ol>{nav_items}</ol></nav></body></html>'
    ).encode('utf-8')

    with zipfile.ZipFile(out_path, 'w') as out:
        out.writestr('mimetype', files.pop('mimetype'), compress_type=zipfile.ZIP_STORED)
        for name, data in files.items():
            out.writestr(name, data, compress_type=zipfile.ZIP_DEFLATED)

    return {'chapters': len(chapters), 'images': len(images), 'folder': folder}


if __name__ == '__main__':
    if len(sys.argv) < 4:
        raise SystemExit(__doc__)
    info = build(sys.argv[1], sys.argv[2], sys.argv[3])
    print(info)
