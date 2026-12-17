import subprocess, sys, re, time
label = sys.argv[1]; W = int(sys.argv[2]); H = int(sys.argv[3])
def dump():
    subprocess.run(['adb','shell','uiautomator','dump','/sdcard/u.xml'], capture_output=True)
    return subprocess.run(['adb','shell','cat','/sdcard/u.xml'], capture_output=True, text=True).stdout
for _ in range(14):
    x = dump()
    for m in re.finditer(r'<node[^>]*>', x):
        t = m.group(0)
        d = re.search(r'content-desc="([^"]*)"', t); tx = re.search(r'text="([^"]*)"', t)
        v = (tx.group(1) if tx else '') + '|' + (d.group(1) if d else '')
        if label not in v: continue
        b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', t)
        if not b: continue
        x1, y1, x2, y2 = map(int, b.groups())
        if x1 >= 0 and x2 <= W and y2 <= H and x2 > x1:
            subprocess.run(['adb','shell','input','tap',str((x1+x2)//2),str((y1+y2)//2)])
            print('HTAP', label, (x1,y1,x2,y2)); sys.exit(0)
    subprocess.run(['adb','shell','input','swipe',str(int(W*0.85)),str(int(H/6)),str(int(W*0.15)),str(int(H/6)),'300'])
    time.sleep(1)
print('HNOTFOUND', label); sys.exit(1)
