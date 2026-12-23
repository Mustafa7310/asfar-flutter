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

def _run(args, text=True):
    """نداء adb بمهلة: تفريغ الواجهة قد يتعلّق، ولا نريد سكربتًا ينتظر للأبد."""
    try:
        return subprocess.run(args, capture_output=True, text=text, timeout=60)
    except (subprocess.TimeoutExpired, FileNotFoundError, PermissionError, OSError) as e:
        return subprocess.CompletedProcess(args, 124, '' if text else b'', str(e))


def dump():
    _run(['adb', 'shell', 'uiautomator', 'dump', '/sdcard/t.xml'])
    return _run(['adb', 'shell', 'cat', '/sdcard/t.xml']).stdout

def h():
    out = _run(['adb', 'shell', 'wm', 'size']).stdout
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

# ١) عنصر معنون يحمل الكلمة (أفضل حالة)
for x1, y1, x2, y2, label, clickable in sorted(items):
    if target in label:
        x, y = (x1 + x2) // 2, (y1 + y2) // 2
        print(f'TOPBAR_TAP {target} at {x},{y} ({label})')
        _run(['adb', 'shell', 'input', 'tap', str(x), str(y)])
        sys.exit(0)

# ٢) لا وصف ولا نص: الجرس أيقونة صامتة. في هذا الشريط الأيقونات الصامتة مرتّبة
#    من اليسار: القائمة ثم الجرس، فالثانية هي الجرس. لا نخمّن إحداثيًا: نأخذ
#    العقدة نفسها من التفريغ ونطبع قائمتها كاملة.
# العقد الصامتة القابلة للنقر فقط: طبقة شريط الحالة (clickable=0) ليست زرًّا،
# وكانت تُحسب فتنزاح الفهرسة. بعد استبعادها يبقى: أيقونة القائمة ثم الجرس.
unlabeled = [(x1, y1, x2, y2) for x1, y1, x2, y2, label, clickable in sorted(items) if not label and clickable]
print(f'TOPBAR_UNLABELED_CLICKABLE count={len(unlabeled)}')
for i, (x1, y1, x2, y2) in enumerate(unlabeled, 1):
    print(f'  idx={i} at {(x1+x2)//2},{(y1+y2)//2} bounds=({x1},{y1},{x2},{y2})')
print('TOPBAR_ALL:')
for x1, y1, x2, y2, label, clickable in sorted(items):
    print(f'  {(x1+x2)//2} {(y1+y2)//2} clickable={int(clickable)} "{label}"')
if len(unlabeled) >= 2:
    x1, y1, x2, y2 = unlabeled[1]
    x, y = (x1 + x2) // 2, (y1 + y2) // 2
    print(f'TAPPED_UNLABELED idx=2 at {x},{y} bounds=({x1},{y1},{x2},{y2})')
    _run(['adb', 'shell', 'input', 'tap', str(x), str(y)])
    sys.exit(0)
print('TOPBAR_NO_MATCH (أقل من عقدتين صامتتين) — لا ننقر')
sys.exit(1)
