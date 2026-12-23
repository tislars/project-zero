"""Paints the rendered models as old table-top miniatures and packs one atlas per army for the staff map."""
import sys, os
from concurrent.futures import ProcessPoolExecutor
from PIL import Image, ImageFilter, ImageEnhance, ImageDraw
import numpy as np
S=os.environ['WORK']+'/'; sys.path.insert(0,os.environ['REPO']+'/tools'); import build_unit_art as B
w,h=192,168
def paint(name):
    src=Image.open(S+f'units/{name}.png').convert('RGBA'); src=src.crop(src.getbbox())
    k=560/max(src.width,src.height); src=src.resize((round(src.width*k),round(src.height*k)),Image.LANCZOS)
    a=np.asarray(src).astype(float)/255; rgb,al=a[...,:3],a[...,3]
    L=rgb.mean(2); g=lambda x,r:np.asarray(Image.fromarray((np.clip(x,0,1)*255).astype('uint8')).filter(ImageFilter.GaussianBlur(r))).astype(float)/255
    m=np.maximum(g(al,6),.02); local=g(L*al,6)/m
    edge=np.clip(L-local,-.25,.25)
    out=rgb*(1+np.clip(edge,-1,0)*3.0)[...,None]                 # dark wash in the creases
    out+=np.clip(edge,0,1)[...,None]*np.array([.6,.55,.42])       # dry brush on the edges
    r=np.random.default_rng(3); n=np.asarray(Image.fromarray((r.random((src.height//5+2,src.width//5+2))*255).astype('uint8')).resize(src.size,Image.BICUBIC)).astype(float)/255
    out*=(.90+.20*n)[...,None]
    low=np.linspace(0,1,src.height)[:,None]**4*.28                # dust from below
    out=out*(1-low[...,None])+np.array([.42,.36,.25])*low[...,None]
    grey=out.mean(2,keepdims=True); out=(grey+(out-grey)*.72)*1.08; out=np.clip(out,0,1)**1.08*np.array([1.05,1.0,.90])
    return Image.fromarray((np.dstack([np.clip(out,0,1),al])*255).astype('uint8'))
def nation(n):
    now=Image.open(S+'g/data/unit_art.png').convert('RGBA'); out=now.copy()
    for i,c in enumerate(B.CELLS):
        p=(i%4*w,i//4*h); im=Image.new('RGBA',(w,h))
        if c in('badge','white','burst','eye'): continue
        if c=='smoke': im=ImageEnhance.Brightness(now.crop((*p,p[0]+w,p[1]+h)).filter(ImageFilter.GaussianBlur(7))).enhance(.55)
        elif not c.endswith('_paint'):
            b=c.replace('_small',''); b='motorised' if b=='motorised_fire' else b
            s=paint(f'{n}_{b}'); k=min(w*.95/s.width,h*.88/s.height); s=s.resize((round(s.width*k),round(s.height*k)),Image.LANCZOS)
            im.alpha_composite(s,((w-s.width)//2,round(51*3-s.height+4))); a=im.getchannel('A')
            o=Image.new('RGBA',(w,h)); sh=Image.new('L',(w,h)); ImageDraw.Draw(sh).ellipse([w*.12,h*.76,w*.98,h*.98],fill=150); o.putalpha(sh.filter(ImageFilter.GaussianBlur(7)))
            rim=Image.new('RGBA',(w,h),(20,15,9,255)); rim.putalpha(a.filter(ImageFilter.MaxFilter(5)).filter(ImageFilter.GaussianBlur(.8)).point(lambda v:v*.85))
            o.alpha_composite(rim); o.alpha_composite(im); im=o
        out.paste(im,p)
    out.save(S+f'g/data/unit_art_2_{n}.png')
if __name__=='__main__':
    with ProcessPoolExecutor(4) as ex: list(ex.map(nation,['DEU','POL','FRA','GBR']))
    c=Image.new('RGB',(2000,1500),(150,134,100))
    for j,n in enumerate(['DEU','POL','FRA','GBR']):
        for i,u in enumerate('infantry armour artillery motorised armoured_car'.split()):
            s=paint(f'{n}_{u}'); s.thumbnail((340,300),Image.LANCZOS); x,y=200+400*i,350+370*j
            sh=Image.new('L',c.size); ImageDraw.Draw(sh).ellipse([x-170,y-45,x+185,y+18],fill=150); c.paste((45,33,18),mask=sh.filter(ImageFilter.GaussianBlur(10))); c.paste(s,(x-s.width//2,y-s.height),s)
    c.save(S+'line.png')
