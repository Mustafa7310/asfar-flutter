"""يطبع عناصر الشريط العلوي القابلة للنقر من تفريغ الواجهة، بلا تخمين إحداثيات.

الاستخدام:
  python3 tools_review/topbar.py list          # كل عناصر الشريط العلوي: x y desc/text
  python3 tools_review/topbar.py tap إشعار     # ينقر أول عنصر وصفه/نصه يحوي الكلمة

الشريط العلوي = أعلى ١٢٪ من الشاشة. لا يخترع موضعًا: إن لم يجد شيئًا يخرج بالرمز 1
ويطبع ما رآه، فيعرف السجل الحقيقة بدل أن يقع النقر في مكان عشوائي.
"""
import re
import subprocess
import sys

def dump():
    subprocess.run(['adb', 'shell', 'uiautomator', 'dump', '/sdcard/t.xml'], capture_output=True)
    return subprocess.run(['adb', 'shell', 'cat', '/sdcard/t.xml'], capture_output=True, text=True).stdout

def h():
    out = subprocess.run(['adb', 'shell', 'wm', 'size'], capture_output=True, text=True).stdout
    m = re.search(r'(\d+)x(\d+)', out)
    return int(m.group(2)) if m else 2340

xml = dump()
H = h()
band = H * 12 // 100
items = []
for m in re.finditer(r'<node[^>]*>', xml):
    tag = m.group(0)
    b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', tag)
    if not b:
        continue
    x1, y1, x2, y2 = map(int, b.groups())
    if y2 > band or (x2 - x1) < 8 or (y2 - y1) < 8:
        continue
    txt = re.search(r'text="([^"]*)"', tag)
    desc = re.search(r'content-desc="([^"]*)"', tag)
    clickable = 'clickable="true"' in tag
    label = ((txt.group(1) if txt else '') + '|' + (desc.group(1) if desc else '')).strip('|')
    items.append((x1, y1, x2, y2, label, clickable))

mode = sys.argv[1] if len(sys.argv) > 1 else 'list'
if mode == 'list':
    for x1, y1, x2, y2, label, clickable in sorted(items):
        print(f'{(x1+x2)//2} {(y1+y2)//2} {int(clickable)} {label}')
    sys.exit(0)

target = sys.argv[2] if len(sys.argv) > 2 else 'إشعار'
for x1, y1, x2, y2, label, clickable in sorted(items):
    if target in label:
        x, y = (x1 + x2) // 2, (y1 + y2) // 2
        print(f'TOPBAR_TAP {target} at {x},{y} ({label})')
        subprocess.run(['adb', 'shell', 'input', 'tap', str(x), str(y)])
        sys.exit(0)
print(f'TOPBAR_NO_MATCH {target}')
for x1, y1, x2, y2, label, clickable in sorted(items):
    print(f'  {(x1+x2)//2} {(y1+y2)//2} {int(clickable)} {label}')
sys.exit(1)
