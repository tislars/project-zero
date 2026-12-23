"""Relief, water and land-cover layers on the game map's pixel grid."""
import json, math, sys
import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage as nd
Image.MAX_IMAGE_PIXELS=None
import os; S=os.environ['WORK']; G=S+'/g/data'
P=json.load(open(G+'/provinces.json')); W,H=4096,3763
mil=lambda la:1.25*math.log(math.tan(math.pi/4+0.4*math.radians(la)))
C={'London':(51.5002,-.1262),'Berlin':(52.5218,13.4015),'Paris':(48.8667,2.3333),'Madrid':(40.4,-3.6834),'Rome':(41.896,12.4833),'Warsaw':(52.25,21.0),'Lisbon':(38.7227,-9.1449),'Copenhagen':(55.6786,12.5635)}
pts=[(C[p['city']['name']],p['city']['position']) for p in P if p['city'] and p['city']['name'] in C]
ax,bx=np.polyfit([c[1] for c,_ in pts],[q[0] for _,q in pts],1)
ay,by=np.polyfit([mil(c[0]) for c,_ in pts],[q[1] for _,q in pts],1)
print('fit residuals px',[(round(ax*c[1]+bx-q[0],1),round(ay*mil(c[0])+by-q[1],1)) for c,q in pts])
px=lambda lon,lat:(ax*lon+bx, ay*mil(max(-80,min(80,lat)))+by)
# elevation
xs=range(118,149);ys=range(69,103)
E=np.zeros((len(ys)*256,len(xs)*256),np.float32)
for j,y in enumerate(ys):
    for i,x in enumerate(xs):
        a=np.asarray(Image.open(f'{S}/geo/t/{x}_{y}.png').convert('RGB')).astype(np.float32)
        E[j*256:j*256+256,i*256:i*256+256]=a[...,0]*256+a[...,1]+a[...,2]/256-32768
lon=(np.arange(W)+.5-bx)/ax
m=(np.arange(H)+.5-by)/ay; lat=(np.degrees(np.arctan(np.exp(m/1.25)))-45)/0.4
wx=(lon+180)/360*65536-118*256-.5
wy=(1-np.arcsinh(np.tan(np.radians(lat)))/math.pi)/2*65536-69*256-.5
yy,xx=np.meshgrid(wy,wx,indexing='ij')
e=nd.map_coordinates(nd.gaussian_filter(E,.6),[yy,xx],order=1,mode='nearest')
def polys(name,close=True):
    im=Image.new('L',(W*2,H*2),0);d=ImageDraw.Draw(im)
    for f in json.load(open(f'{S}/geo/ne/{name}.geojson'))['features']:
        g=f['geometry']
        if not g: continue
        for poly in ([g['coordinates']] if g['type']=='Polygon' else g['coordinates']):
            o=poly[0]
            if max(p[0] for p in o)<-14 or min(p[0] for p in o)>29 or max(p[1] for p in o)<33 or min(p[1] for p in o)>64: continue
            for k,r in enumerate(poly): d.polygon([(2*a,2*b) for a,b in (px(*p[:2]) for p in r)],fill=255 if k==0 else 0)
    return np.asarray(im.resize((W,H),Image.BOX)).astype(np.float32)/255
ids=np.asarray(Image.open(G+'/provinces.png').convert('RGB')).astype(int); ids=ids[...,0]+256*ids[...,1]
land=np.maximum(polys('ne_10m_land'),ids>0); lakes=polys('ne_10m_lakes'); urban=polys('ne_10m_urban_areas')
riv=Image.new('L',(W*2,H*2),0);d=ImageDraw.Draw(riv)
for n in ('ne_10m_rivers_lake_centerlines','ne_10m_rivers_europe'):
    for f in json.load(open(f'{S}/geo/ne/{n}.geojson'))['features']:
        g=f['geometry']
        if not g: continue
        rank=f['properties'].get('scalerank') or 8
        for l in ([g['coordinates']] if g['type']=='LineString' else g['coordinates']):
            q=[(2*a,2*b) for a,b in (px(*p[:2]) for p in l)]
            if max(p[0] for p in q)<0 or min(p[0] for p in q)>2*W: continue
            w=6 if rank<=3 else 5 if rank<=5 else 3 if rank<=7 else 2
            d.line(q,fill=255 if rank<=7 else 170,width=w,joint='curve')
water=np.maximum(np.asarray(riv.resize((W,H),Image.BOX)).astype(np.float32)/255,lakes)
def shade(z,k):
    gy,gx=np.gradient(z); gx*=k;gy*=k
    n=np.sqrt(gx*gx+gy*gy+1); l=np.array([-.55,-.6,.58]);l/=np.linalg.norm(l)
    return (-gx*l[0]-gy*l[1]+l[2])/n
le=np.maximum(e,0)
flat=shade(le,0)[0,0]
s=.5*shade(le,.0125)+.3*shade(nd.gaussian_filter(le,3),.028)+.2*shade(nd.gaussian_filter(le,9),.05)
s=np.clip(.5+(s-flat)*.95,0,1)
sea=shade(nd.gaussian_filter(np.minimum(e,0),2),.004)
sea=np.clip(.5+(sea-flat)*.8,0,1)
s=np.where(land>.5,s,sea)
el=np.where(land>.5,.5+.5*np.sqrt(np.clip(e/3200,0,1)),.5-.5*np.sqrt(np.clip(-e/3500,0,1)))
Image.fromarray((np.dstack([s,el,water])*255).astype(np.uint8)).save(G+'/relief.png')
# cover: forest density from the game's own terrain, textured; urban; land mask
t={p['id']:p['terrain'] for p in P}; print({v:list(t.values()).count(v) for v in set(t.values())})
lut=np.array([{'forest':1.,'hills':.42,'mountains':.5}.get(t.get(i),.16) for i in range(ids.max()+1)],np.float32)
base=nd.gaussian_filter(lut[ids],14)
rng=np.random.default_rng(4); noise=np.zeros((H,W),np.float32)
for c,w in ((60,.4),(22,.35),(8,.25)):
    g=rng.random((H//c+3,W//c+3)).astype(np.float32); noise+=w*nd.zoom(g,c,order=3)[:H,:W]
noise=(noise-noise.mean())/noise.std()
f=np.clip((base*2.3-1.15+noise*.55)*2.2+.5,0,1)*(e<1900)*(urban<.5)*(water<.4)
stip=nd.gaussian_filter(rng.random((H,W)).astype(np.float32),1.0); stip=(stip-stip.mean())/stip.std()
f=np.clip(f*(.8+.2*stip),0,1)
u=np.maximum(urban*(.65+.35*(nd.gaussian_filter(rng.random((H,W)),.8)>.5)),0)
Image.fromarray((np.dstack([f,u,land])*255).astype(np.uint8)).save(G+'/cover.png')
