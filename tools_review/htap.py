import subprocess, sys, re, time
label = sys.argv[1]; W = int(sys.argv[2]); H = int(sys.argv[3])
anchor = sys.argv[4] if len(sys.argv) > 4 else 'القراءات'
def dump():
    subprocess.run(['adb','shell','uiautomator','dump','/sdcard/u.xml'], capture_output=True)
    return subprocess.run(['adb','shell','cat','/sdcard/u.xml'], capture_output=True, text=True).stdout
def nodes(x):
    for m in re.finditer(r'<node[^>]*>', x):
        t = m.group(0)
        d = re.search(r'content-desc="([^"]*)"', t); tx = re.search(r'text="([^"]*)"', t)
        b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', t)
        if not b: continue
        yield ((tx.group(1) if tx else '') + '|' + (d.group(1) if d else '')), tuple(map(int, b.groups()))
ybar = None
for _ in range(24):
    x = dump()
    if ybar is None:
        for v, (x1, y1, x2, y2) in nodes(x):
            if anchor in v and x1 >= 0 and x2 <= W and y2 <= H:
                ybar = (y1 + y2) // 2; break
    for v, (x1, y1, x2, y2) in nodes(x):
        if label in v and x1 >= 0 and x2 <= W and y2 <= H and x2 > x1:
            subprocess.run(['adb','shell','input','tap',str((x1+x2)//2),str((y1+y2)//2)])
            print('HTAP', label, (x1,y1,x2,y2)); sys.exit(0)
    y = ybar if ybar else int(H*0.16)
    subprocess.run(['adb','shell','input','swipe',str(int(W*0.12)),str(y),str(int(W*0.88)),str(y),'600'])
    time.sleep(1)
print('HNOTFOUND', label, 'ybar=', ybar); sys.exit(1)
