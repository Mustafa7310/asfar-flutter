import subprocess, sys, re
target = sys.argv[1]
subprocess.run(['adb','shell','uiautomator','dump','/sdcard/u.xml'], capture_output=True)
xml = subprocess.run(['adb','shell','cat','/sdcard/u.xml'], capture_output=True, text=True).stdout
best = None
for m in re.finditer(r'<node[^>]*>', xml):
    tag = m.group(0)
    txt = re.search(r'text="([^"]*)"', tag)
    desc = re.search(r'content-desc="([^"]*)"', tag)
    b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', tag)
    if not b: continue
    t = (txt.group(1) if txt else '') + '|' + (desc.group(1) if desc else '')
    if target in t:
        x1, y1, x2, y2 = map(int, b.groups())
        best = ((x1 + x2) // 2, (y1 + y2) // 2)
        break
if best:
    print(best[0], best[1])
    sys.exit(0)
sys.exit(1)
