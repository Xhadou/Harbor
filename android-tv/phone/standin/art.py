# Made-up pictures for the stand-in service: landscapes, posters, faces, lettering, marks.
# Needs numpy and pillow, and in $HARBOR_STANDIN/fonts the six fonts named below, from github.com/google/fonts.
import io, os, math, random, hashlib, threading
import numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageFilter
HERE=os.environ.get('HARBOR_STANDIN') or os.path.dirname(os.path.abspath(__file__)); KEPT=os.path.join(HERE,'pics'); os.makedirs(KEPT,exist_ok=True)
F=lambda n:os.path.join(HERE,'fonts',n)
FONTS=[F('BebasNeue-Regular.ttf'),F('Cinzel%5Bwght%5D.ttf'),F('PlayfairDisplay%5Bwght%5D.ttf'),F('Oswald%5Bwght%5D.ttf'),F('AbrilFatface-Regular.ttf'),F('JosefinSans%5Bwght%5D.ttf')]
# sky above, sky below, light, far hills, near hills
P=[((18,24,58),(214,112,86),(255,214,160),(92,58,92),(16,14,32)),((8,30,48),(70,140,150),(230,250,240),(28,74,88),(6,20,28)),
((52,18,40),(240,150,70),(255,232,170),(130,48,52),(32,10,22)),((16,16,20),(110,120,135),(240,240,245),(54,60,70),(12,12,16)),
((24,50,40),(190,205,140),(255,250,210),(60,96,70),(12,28,20)),((40,20,70),(210,110,170),(255,210,230),(90,44,110),(22,10,40)),
((90,120,150),(240,220,190),(255,255,240),(120,130,140),(40,44,54)),((70,10,14),(200,50,36),(255,190,120),(100,18,20),(20,4,8)),
((6,10,26),(30,60,120),(200,220,255),(18,34,72),(4,8,20)),((110,80,40),(235,190,110),(255,245,200),(150,104,56),(48,30,16))]
def noise(r,n,rough):
    a=np.zeros(n); f=2.0; amp=1.0; x=np.linspace(0,1,n)
    while f<n/4:
        k=r.random(int(f)+3); a+=np.interp(x*f,np.arange(len(k)),k)*amp; f*=2; amp*=rough
    return (a-a.min())/(a.max()-a.min()+1e-9)
def scene(seed,w,h):
    r=np.random.default_rng(seed); c=[np.array(x,float) for x in P[seed%len(P)]]; kind=(seed//3)%5
    y=np.linspace(0,1,h)[:,None]; x=np.linspace(0,1,w)[None,:]
    im=c[0]*(1-y[...,None]**.9)+c[1]*(y[...,None]**.9)
    im=np.broadcast_to(im,(h,w,3)).copy()
    lx,ly=r.uniform(.25,.75),r.uniform(.2,.42); asp=h/w
    d=np.sqrt((x-lx)**2+((y-ly)*asp)**2)
    im+= (c[2]-im)*(np.exp(-(d/.28)**2)*.55)[...,None]
    rad=r.uniform(.05,.11); im=np.where((d<rad)[...,None],c[2],im)
    if kind in(3,4):
        s=r.random((h,w))>.9985; im=np.where((s&(y<.5))[...,None],240,im)
    px=np.arange(w); yy=np.arange(h)[:,None]
    n=4
    for i in range(n):
        t=i/(n-1); col=c[3]*(1-t)+c[4]*t; base=.5+.13*i
        if kind==1:   # a town
            top=np.zeros(w); q=0
            while q<w:
                b=int(w*r.uniform(.03,.09))+1; top[q:q+b]=base-r.uniform(0,.22)*(1-.4*t); q+=b
        else: top=base-(noise(r,w,.5 if kind!=2 else .3)*(.26 if kind!=2 else .07))
        m=yy>=(top*h)[None,:]
        im=np.where(m[...,None],col,im)
        if kind==1 and i>0:
            win=(r.random((h//6+1,w//5+1))>.86).repeat(6,0).repeat(5,1)[:h,:w]; g=((yy%6)<3)&((px[None,:]%5)<3)
            im=np.where((m&win&g&(yy<h*.86))[...,None],np.array([255,214,140])*(.4+.5*t),im)
        fog=np.clip(1-np.abs(yy/h-(base+.1))/.12,0,1)*.18*(1-t); im+=(c[1]-im)*fog[...,None]
    if kind==2:     # the sea, and a lighthouse
        sea=yy>h*.72; ripple=(np.sin(yy*.9+np.sin(px[None,:]*.05)*2)>.75); im=np.where((sea&ripple&(np.abs(x-lx)<.05+.35*(yy/h-.72)))[...,None],c[2]*.8,im)
    img=Image.fromarray(np.clip(im+r.normal(0,3.2,(h,w,1)),0,255).astype('uint8'))
    if kind in(2,0):
        g=ImageDraw.Draw(img); X=int(w*(.8 if lx<.5 else .2)); B=int(h*.74); H=int(h*.24); W=max(4,int(min(w,h)*.045)); col=tuple(int(v) for v in c[4])
        if kind==2:
            g.polygon([(X-W,B),(X+W,B),(X+W*.6,B-H),(X-W*.6,B-H)],fill=col); g.rectangle([X-W*.75,B-H-W,X+W*.75,B-H],fill=tuple(int(v) for v in c[2])); g.polygon([(X-W,B-H-W),(X+W,B-H-W),(X,B-H-W*2)],fill=col)
        else:
            for k in range(9):
                tx=int(w*r.uniform(0,1)); th=int(h*r.uniform(.07,.16)); g.polygon([(tx-th*.2,h*.95),(tx+th*.2,h*.95),(tx,h*.95-th*1.6)],fill=col)
    return img
def wrap(name):
    w=name.upper().split(); 
    if len(w)<3: return w
    small={'THE','A','OF','AND','IN','TO','AT','ON','FOR'}; out=[]; cur=''
    for q in w:
        if cur and len(cur)+len(q)>9 and not cur.split()[-1] in small: out.append(cur); cur=q
        else: cur=(cur+' '+q).strip()
    return out+[cur]
def lettering(name,seed,w,color=(255,255,255)):
    lines=wrap(name); f=FONTS[seed%len(FONTS)]; size=400
    while size>8:
        font=ImageFont.truetype(f,size)
        try: font.set_variation_by_axes([700])
        except Exception: pass
        ws=[font.getbbox(l) for l in lines]
        if max(b[2] for b in ws)<=w: break
        size=int(size*.9)
    lh=int(size*1.02); im=Image.new('RGBA',(w,lh*len(lines)+size//3),(0,0,0,0)); g=ImageDraw.Draw(im)
    for i,l in enumerate(lines): g.text((w/2,i*lh),l,font=font,fill=color+(255,),anchor='ma')
    return im.crop(im.getbbox())
def poster(seed,name,w,h):
    im=scene(seed,w,h).convert('RGB'); a=np.asarray(im).astype(float); y=np.linspace(0,1,h)[:,None,None]
    a*=1-np.clip((y-.55)/.45,0,1)*.7; im=Image.fromarray(a.astype('uint8'))
    t=lettering(name,seed,int(w*.82)); 
    if t.height>h*.36: t=t.resize((int(t.width*h*.36/t.height),int(h*.36)))
    im.paste(t,((w-t.width)//2,int(h*.93)-t.height),t); return im
SKIN=[(236,200,172),(214,170,134),(176,124,90),(120,80,56),(244,214,190),(148,100,72)]; HAIR=[(30,22,20),(72,46,30),(150,104,60),(196,190,186),(100,40,24),(20,20,26)]
def face(seed,w,h):
    r=random.Random(seed*7919); a,b=P[seed%len(P)][0],P[seed%len(P)][1]; S=2; W,H=w*S,h*S
    y=np.linspace(0,1,H)[:,None,None]; bg=np.array(a)*(1-y)+np.array(b)*.6*y; im=Image.fromarray(np.broadcast_to(bg,(H,W,3)).astype('uint8').copy()); g=ImageDraw.Draw(im)
    sk=r.choice(SKIN); ha=r.choice(HAIR); cl=tuple(int(v*.8) for v in P[(seed*3+1)%len(P)][3]); cx=W/2; cy=H*.42; R=W*.2; long=r.random()<.5
    if long: g.rounded_rectangle([cx-R*1.32,cy-R*1.35,cx+R*1.32,cy+R*2.1],R*1.1,fill=ha)
    g.rounded_rectangle([cx-W*.38,cy+R*1.75,cx+W*.38,H*1.2],W*.2,fill=cl)
    dk=tuple(int(v*.82) for v in sk); g.rounded_rectangle([cx-R*.42,cy+R*.7,cx+R*.42,cy+R*2.1],R*.4,fill=dk)
    g.ellipse([cx-R,cy-R*1.25,cx+R,cy+R*1.3],fill=sk)
    g.pieslice([cx-R*1.1,cy-R*1.5,cx+R*1.1,cy+R*.75],180+r.uniform(-14,14),360+r.uniform(-14,14),fill=ha)
    for s in(-1,1):
        g.ellipse([cx+s*R*.4-R*.1,cy+R*.02-R*.07,cx+s*R*.4+R*.1,cy+R*.02+R*.09],fill=(30,24,24)); g.line([cx+s*R*.22,cy-R*.18,cx+s*R*.6,cy-R*.2],fill=ha,width=int(R*.08))
    g.line([cx,cy+R*.1,cx-R*.07,cy+R*.42,cx+R*.06,cy+R*.45],fill=dk,width=int(R*.06)); g.arc([cx-R*.32,cy+R*.45,cx+R*.32,cy+R*.85],20,160,fill=(150,70,66),width=int(R*.08))
    return im.resize((w,h),Image.LANCZOS)
def mark(seed,name,w,h):
    im=Image.new('RGB',(w,h),P[seed%len(P)][3]); t=lettering(name[:2],seed,int(w*.5)); im.paste(t,((w-t.width)//2,(h-t.height)//2),t); return im
lock=threading.Semaphore(3)
def get(kind,seed,name,w,h):
    alpha=kind=='logo'; f=os.path.join(KEPT,f'{kind}-{seed}-{hashlib.md5(name.encode()).hexdigest()[:6]}-{w}x{h}.'+('png' if alpha else 'jpg'))
    if not os.path.exists(f):
        with lock:
            im={'scene':lambda:scene(seed,w,h),'poster':lambda:poster(seed,name,w,h),'face':lambda:face(seed,w,h),'mark':lambda:mark(seed,name,w,h),'logo':lambda:lettering(name,seed,w)}[kind]()
            b=io.BytesIO(); im.save(b,'PNG') if alpha else im.save(b,'JPEG',quality=88); open(f+f'.{threading.get_ident()}','wb').write(b.getvalue()); os.replace(f+f'.{threading.get_ident()}',f)
    return open(f,'rb').read(),('image/png' if alpha else 'image/jpeg')
if __name__=='__main__':
    s=Image.new('RGB',(1500,900))
    for i in range(10): s.paste(poster(i*7+i,["The Glass Harbour","Night Ferry","Salt and Cinder","A Quiet Orbit","Paper Lanterns"][i%5],240,360),(i%6*250,i//6*370))
    for i in range(6): s.paste(face(i,150,225),(i*160,745-75))
    s.save(os.path.join(HERE,'art.png'))
