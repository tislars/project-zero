import math,sys,os,urllib.request,ssl
from concurrent.futures import ThreadPoolExecutor
out=sys.argv[1]; Z=8;n=2**Z
ty=lambda la:int((1-math.asinh(math.tan(math.radians(la)))/math.pi)/2*n)
xs=range(int((-14+180)/360*n),int((29+180)/360*n)+1); ys=range(ty(63.5),ty(33.5)+1)
ctx=ssl.create_default_context(cafile='/root/.ccr/ca-bundle.crt')
def get(p):
    f=f'{out}/{p[0]}_{p[1]}.png'
    if os.path.exists(f): return
    for i in range(4):
        try:
            d=urllib.request.urlopen(f'https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{Z}/{p[0]}/{p[1]}.png',context=ctx,timeout=20).read(); open(f,'wb').write(d); return
        except Exception as e: err=e
    print(p,err)
with ThreadPoolExecutor(24) as ex: list(ex.map(get,[(x,y) for x in xs for y in ys]))
print(xs,ys,len(os.listdir(out)))
