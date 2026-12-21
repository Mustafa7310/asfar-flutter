import zlib, re, sys, os, base64, html as H
def streams(d):
    out=[]
    i=0; n=len(d)
    while i < n-2:
        if d[i]==0x78 and d[i+1] in (0x01,0x9c,0xda):
            try:
                o=zlib.decompressobj(); r=o.decompress(d[i:], 30_000_000)
                if len(r)>150: out.append((i,r)); i+=2; continue
            except Exception: pass
        i+=1
    return out
def kind(r):
    if r[:3]==b'GIF' or r[:2]==b'BM' or r[:3]==b'\xff\xd8\xff': return 'img'
    if b'<html' in r[:400].lower() or b'<!doctype html' in r[:200].lower(): return 'html'
    return 'x'
def mime(b):
    if b[:3]==b'GIF': return 'image/gif'
    if b[:2]==b'BM': return 'image/bmp'
    if b[:3]==b'\xff\xd8\xff': return 'image/jpeg'
    if b[:8]==b'\x89PNG\r\n\x1a\n': return 'image/png'
    return 'application/octet-stream'
def build(src, outhtml):
    d=open(src,'rb').read()
    ss=streams(d)
    pages=[(i,r) for i,r in ss if kind(r)=='html']
    imgs=[(i,r) for i,r in ss if kind(r)=='img']
    used=set(); parts=[]
    for pi,(off,r) in enumerate(pages):
        t=r.decode('cp1256','replace')
        # fix refs: assign images in order, preferring streams after this page
        refs=re.findall(r'src="([^"]+)"', t, flags=re.I)
        for ref in refs:
            cand=None
            for j,(io,ir) in enumerate(imgs):
                if j in used: continue
                if io>off: cand=j; break
            if cand is None:
                for j in range(len(imgs)-1,-1,-1):
                    if j not in used: cand=j; break
            if cand is None: continue
            used.add(cand); ir=imgs[cand][1]
            uri='data:%s;base64,%s'%(mime(ir), base64.b64encode(ir).decode())
            t=re.sub(r'src="%s"'%re.escape(ref), 'src="%s"'%uri, t, count=1, flags=re.I)
        t=re.sub(r'<head[^>]*>', '<head><meta charset="utf-8"><style>body{font-family:"Noto Naskh Arabic","Noto Sans Arabic",serif;font-size:15pt;line-height:1.9;direction:rtl;text-align:right;margin:2cm} img{max-width:100%}</style>', t, count=1, flags=re.I)
        parts.append('<div style="page-break-after:always">%s</div>'%t)
    open(outhtml,'w',encoding='utf-8').write('<html><head><meta charset="utf-8"></head><body>'+''.join(parts)+'</body></html>')
    return len(pages), len(imgs), len(used)
if __name__=='__main__':
    print(build(sys.argv[1], sys.argv[2]))
