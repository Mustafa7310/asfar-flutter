"""أدوات واجهة من تفريغ uiautomator: بحث بالاسم، نقر بمركز العقدة، انتظار نص، وفحص المقدمة.

لا إحداثيات مخمّنة في أي أمر: كل نقر يأتي من عقدة موجودة في التفريغ، ويُطبع مع حدودها
حتى يظهر في السجل ما نُقر بالضبط.

الاستخدام:
  python3 tools_review/ui.py tap "القراءة"     # ينقر أول عقدة نصها/وصفها مطابق
  python3 tools_review/ui.py assert "إصحاح" 8  # ينتظر ظهور النص حتى ٨ ثوانٍ
  python3 tools_review/ui.py fg                # هل التطبيق في المقدمة؟
  python3 tools_review/ui.py visible           # أول ١٦ نصًّا ظاهرًا
  python3 tools_review/ui.py nodes             # كل العقد (للتشخيص)
"""
import re
import subprocess
import sys
import time

PKG = 'it.plus.asfar.asfar'


def _run(args, text=True):
    """نداء adb بمهلة: تفريغ الواجهة قد يتعلّق، ولا نريد سكربتًا ينتظر للأبد."""
    try:
        return subprocess.run(args, capture_output=True, text=text, timeout=60)
    except (subprocess.TimeoutExpired, FileNotFoundError, PermissionError, OSError) as e:
        return subprocess.CompletedProcess(args, 124, '' if text else b'', str(e))


def dump():
    _run(['adb', 'shell', 'uiautomator', 'dump', '/sdcard/u.xml'])
    return _run(['adb', 'shell', 'cat', '/sdcard/u.xml']).stdout


def nodes(xml):
    out = []
    for m in re.finditer(r'<node[^>]*>', xml):
        tag = m.group(0)
        b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', tag)
        if not b:
            continue
        x1, y1, x2, y2 = map(int, b.groups())
        t = re.search(r'text="([^"]*)"', tag)
        d = re.search(r'content-desc="([^"]*)"', tag)
        p = re.search(r'package="([^"]*)"', tag)
        out.append({
            'bounds': (x1, y1, x2, y2),
            'text': (t.group(1) if t else ''),
            'desc': (d.group(1) if d else ''),
            'pkg': (p.group(1) if p else ''),
        })
    return out


def find(ns, label):
    for n in ns:
        if n['text'].strip() == label:
            return n
    for n in ns:
        if n['desc'].strip() == label:
            return n
    for n in ns:
        if label in n['text'] or label in n['desc']:
            return n
    return None


def centre(n):
    x1, y1, x2, y2 = n['bounds']
    return (x1 + x2) // 2, (y1 + y2) // 2


def visible_line(ns, limit=16):
    seen, parts = set(), []
    for n in ns:
        s = n['text'].strip() or n['desc'].strip()
        if not s or s in seen:
            continue
        seen.add(s)
        parts.append(s)
        if len(parts) >= limit:
            break
    return 'VISIBLE: ' + ' | '.join(parts)


def main():
    cmd = sys.argv[1] if len(sys.argv) > 1 else 'visible'
    ns = nodes(dump())

    if cmd == 'tap':
        label = sys.argv[2]
        n = find(ns, label)
        if not n:
            print(f'TAP_NOT_FOUND "{label}"')
            print(visible_line(ns))
            return 1
        x, y = centre(n)
        print(f'TAP "{label}" at {x},{y} bounds={n["bounds"]} text="{n["text"]}" desc="{n["desc"]}"')
        _run(['adb', 'shell', 'input', 'tap', str(x), str(y)])
        return 0

    if cmd == 'assert':
        text = sys.argv[2]
        secs = int(sys.argv[3]) if len(sys.argv) > 3 else 8
        t0 = time.time()
        while True:
            if find(ns, text):
                print(f'ASSERT_OK "{text}" after {time.time() - t0:.1f}s')
                return 0
            if time.time() - t0 >= secs:
                print(f'ASSERT_FAIL "{text}" after {time.time() - t0:.1f}s')
                print(visible_line(ns))
                return 1
            time.sleep(1)
            ns = nodes(dump())

    if cmd == 'fg':
        if any(n['pkg'] == PKG for n in ns):
            print('FG app')
            return 0
        print('FG other')
        print(visible_line(ns))
        return 1

    if cmd == 'tapchild':
        # أول عقدة نصية داخل مساحة المحتوى وليست من عناصر الواجهة المعروفة،
        # تُؤخذ من التفريغ نفسه. تُطبع باسمها وحدودها قبل النقر.
        excl = set(sys.argv[2:])
        size = _run(['adb', 'shell', 'wm', 'size']).stdout
        m = re.search(r'(\d+)x(\d+)', size)
        screen_h = int(m.group(2)) if m else 2340
        cands = []
        for n in ns:
            label = n['text'].strip() or n['desc'].strip()
            if not label or label in excl:
                continue
            x, y = centre(n)
            if y < screen_h * 15 // 100 or y > screen_h * 90 // 100:
                continue
            cands.append((y, x, n, label))
        if not cands:
            print('CHILD_NOT_FOUND')
            print(visible_line(ns))
            return 1
        cands.sort(key=lambda c: (c[0], c[1]))
        _, _, n, label = cands[0]
        x, y = centre(n)
        print(f'TAPCHILD "{label}" at {x},{y} bounds={n["bounds"]}')
        _run(['adb', 'shell', 'input', 'tap', str(x), str(y)])
        return 0

    if cmd == 'folderchild':
        # بطاقة مجلد داخل الشجرة: وصفها يحمل «مجلد» (وغالبًا «صورة · »). تُستبعد
        # تبويبات الرأس وعناصر التنقّل بالنص، فلا يُنقر «فيديوهاتي» أو «كتبي» بالخطأ.
        chrome = {'كتبي', 'فيديوهاتي', 'اقتباساتي', 'إضافة', 'عرض قائمة', 'قائمة', 'رجوع', 'تحميل', 'تحميل المجلد'}
        size = _run(['adb', 'shell', 'wm', 'size']).stdout
        m = re.search(r'(\d+)x(\d+)', size)
        screen_h = int(m.group(2)) if m else 2340
        cands = []
        for n in ns:
            label = (n['desc'] or n['text']).strip()
            if not label or label in chrome or n['text'].strip() in chrome:
                continue
            blob = n['desc'] + ' ' + n['text']
            # بطاقة المجلد وحدها: اسمها ثم «<n> صورة · <m> مجلد». فتُستبعد فقرة الرأس
            # («← المجلدات») وتبويبات الشريط، وكل ما يبدأ بسهم رجوع.
            if 'مجلد' not in blob or 'صورة' not in blob:
                continue
            if label.startswith('←') or label.startswith('→') or label in ('المجلدات', 'تحميل', 'قائمة', 'عرض قائمة'):
                continue
            x, y = centre(n)
            if y < screen_h * 18 // 100 or y > screen_h * 92 // 100:
                continue
            cands.append((y, x, n, label))
        if not cands:
            print('NO_SUBFOLDER')
            print(visible_line(ns, 24))
            return 1
        cands.sort(key=lambda c: (c[0], c[1]))
        _, _, n, label = cands[0]
        x, y = centre(n)
        print(f'TAPFOLDER "{label}" at {x},{y} bounds={n["bounds"]}')
        _run(['adb', 'shell', 'input', 'tap', str(x), str(y)])
        return 0

    if cmd == 'visible':
        print(visible_line(ns))
        return 0

    if cmd == 'nodes':
        for n in ns:
            if n['text'].strip() or n['desc'].strip():
                print(n['bounds'], repr(n['text']), repr(n['desc']))
        return 0

    print(f'unknown command {cmd}')
    return 2


if __name__ == '__main__':
    sys.exit(main())
