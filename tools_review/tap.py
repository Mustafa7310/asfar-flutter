import subprocess, sys, re
target = sys.argv[1]
subprocess.run(['adb','shell','uiautomator','dump','/sdcard/u.xml'], capture_output=True)
xml = subprocess.run(['adb','shell','cat','/sdcard/u.xml'], capture_output=True, text=True).stdout
best = None
best_tag = None
for m in re.finditer(r'<node[^>]*>', xml):
    tag = m.group(0)
    txt = re.search(r'text="([^"]*)"', tag)
    desc = re.search(r'content-desc="([^"]*)"', tag)
    b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', tag)
    if not b: continue
    t = (txt.group(1) if txt else '') + '|' + (desc.group(1) if desc else '')
    if target in t:
        x1,y1,x2,y2 = map(int, b.groups())
        cand = ((x1+x2)//2, (y1+y2)//2, t[:60])
        if best is None or target in t.split('|')[0]:
            best = cand
            best_tag = tag
            if target in t.split('|')[0]: break
if best:
    x, y = best[0], best[1]
    if len(sys.argv) > 2 and sys.argv[2] == 'right':
        m = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', best_tag)
        x = int(m.group(3)) - 60
    print('TAP', (x, y, best[2]))
    subprocess.run(['adb','shell','input','tap',str(x),str(y)])
    sys.exit(0)
print('NOTFOUND', target)
sys.exit(1)
