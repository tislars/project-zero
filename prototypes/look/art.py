from PIL import Image, ImageFilter, ImageEnhance, ImageDraw
import numpy as np
import os; S=os.environ['WORK']+'/'
import sys; sys.path.insert(0,os.environ['REPO']+'/tools'); import build_unit_art as B
now=Image.open(S+'g/data/unit_art.png').convert('RGBA'); w,h=192,168
def grime(im,seed):
    a=np.asarray(im).astype(float); r=np.random.default_rng(seed)
    n=np.asarray(Image.fromarray((r.random((h//5,w//5))*255).astype('uint8')).resize((w,h),Image.BICUBIC))/255
    f=np.asarray(Image.fromarray((r.random((h,w))*255).astype('uint8')).filter(ImageFilter.GaussianBlur(.8)))/255
    a[...,:3]*=(.72+.42*n+.5*(f-.5))[...,None]; return Image.fromarray(a.clip(0,255).astype('uint8'))
def cell(name,look):
    base=name.replace('_small','')
    src=Image.open(S+'units/%s.png'%('motorised' if base=='motorised_fire' else base)).convert('RGBA')
    bb=src.getbbox(); src=src.crop(bb); k=min(w*.94/src.width,h*.86/src.height); src=src.resize((round(src.width*k),round(src.height*k)),Image.LANCZOS)
    c=Image.new('RGBA',(w,h)); c.alpha_composite(src,((w-src.width)//2,round(51*3-src.height+4)))
    a=c.getchannel('A')
    if look==3:
        # cut out in one pale tone, with only the deepest shadows left dark
        g=np.asarray(c.convert('L')).astype(float); al=np.asarray(a).astype(float)
        g=np.clip((g/np.percentile(g[al>200],85)),0,1)**.9
        o=np.zeros((h,w,4),'uint8'); o[...,:3]=(60+195*np.clip((g-.12)*1.7,0,1))[...,None]; o[...,3]=al; return Image.fromarray(o)
    c=grime(c,len(name)); c=ImageEnhance.Color(c).enhance(.8); c=ImageEnhance.Brightness(ImageEnhance.Contrast(c).enhance(1.12)).enhance(1.3)
    o=Image.new('RGBA',(w,h))
    sh=Image.new('L',(w,h)); ImageDraw.Draw(sh).ellipse([w*.10,h*.74,w*.95,h*.97],fill=150); sh=sh.filter(ImageFilter.GaussianBlur(9))
    o.putalpha(sh)
    rim=Image.new('RGBA',(w,h),(10,10,8,255)); rim.putalpha(a.filter(ImageFilter.MaxFilter(5)).filter(ImageFilter.GaussianBlur(1)).point(lambda v:v*.8))
    o.alpha_composite(rim); o.alpha_composite(c); return o
for look in (1,2,3,4):
    out=now.copy()
    for i,n in enumerate(B.CELLS):
        p=(i%4*w,i//4*h); im=None
        if n.endswith('_paint'): im=Image.new('RGBA',(w,h))
        elif n in('smoke','badge','white','burst','eye'):
            if n=='smoke': im=ImageEnhance.Brightness(now.crop((*p,p[0]+w,p[1]+h)).filter(ImageFilter.GaussianBlur(7))).enhance(.55)
        else: im=cell(n,look)
        if im: out.paste(im,p)
    out.save(S+f'g/data/unit_art_{look}.png')
