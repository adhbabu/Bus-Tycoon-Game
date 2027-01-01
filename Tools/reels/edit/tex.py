import cv2,numpy as np,json
def key(f):
    im=cv2.imread(f).astype(np.float32);b,g,r=im[...,0],im[...,1],im[...,2];k=g-np.maximum(r,b)
    a=np.clip(1-(k-40)/90,0,1);a=cv2.GaussianBlur(a,(0,0),1.0);a=np.clip((a-.25)/.6,0,1)
    im[...,1]=np.where((a<1)|(k>8),np.minimum(g,r*.78+b*.22+6),g)
    m=(a>.5).astype(np.uint8);n,l,st,_=cv2.connectedComponentsWithStats(m);big=1+st[1:,4].argmax();a*=cv2.dilate((l==big).astype(np.uint8),np.ones((7,7)))
    return im,a
meta={}
# --- yan: profil fonksiyonları ---
pl=cv2.imread('plaka.png',cv2.IMREAD_UNCHANGED);a=pl[...,3]>127;IH,IW=a.shape;PX=486.0
cx=IW//2;rows=[]
for y in range(IH):
    r=a[y]
    if not r[cx]:rows.append(None);continue
    xs=np.where(~r)[0];L=xs[xs<cx].max()+1 if (xs<cx).any() else 0;R=xs[xs>cx].min()-1 if (xs>cx).any() else IW-1;rows.append((L,R))
wmax=max(R-L for L,R in filter(None,rows));roof=next(y for y,v in enumerate(rows) if v and v[1]-v[0]>.86*wmax)
bot=max(y for y,v in enumerate(rows) if v and v[1]-v[0]>.9*wmax)
prof=[]
for y in range(roof,bot+1):
    L,R=rows[y] if rows[y] else (None,None);prof.append([ (IH-y)/PX, L, R])
P=np.array(prof,dtype=float)
# ayna kolu satırlarını (üstten 300-720 px) ön profilde düz çizgiyle geç
ys=np.arange(roof,bot+1);mk=(ys>=300)&(ys<=720);good=~mk
P[mk,2]=np.interp(ys[mk],ys[good],P[good,2])
for c in(1,2):P[:,c]=cv2.GaussianBlur(P[:,c].reshape(-1,1),(1,31),0).ravel()
meta['yan']={'IW':IW,'IH':IH,'PX':PX,'roof_z':(IH-roof)/PX,'bot_z':(IH-bot)/PX,'prof':[[round(z,4),round(l/PX,4),round(r/PX,4)] for z,l,r in P[::6]]}
# --- ön / arka ---
for name in('on','arka'):
    im,al=key(name+'.jpg');m=al>.5;H,W=m.shape;wd=m.sum(1);wm=np.percentile(wd[wd>0],80)
    # gövde genişliği: tamponun biraz üstündeki satırlar
    full=[y for y in range(H) if wd[y]>.93*wm and wd[y]<1.08*wm]
    yb=max(full);yt=min(y for y in range(H) if wd[y]>.55*wm)
    band=m[int(yb-(yb-yt)*.25):yb];cols=np.where(band.mean(0)>.5)[0];x0,x1=cols.min(),cols.max()
    x,y,w,h=cv2.boundingRect(m.astype(np.uint8));out=np.dstack([im,al*255]).astype(np.uint8)[y:y+h,x:x+w];cv2.imwrite(name+'_k.png',out)
    meta[name]={'w':w,'h':h,'x0':int(x0-x),'x1':int(x1-x),'yt':int(yt-y),'yb':int(yb-y)};print(name,meta[name])
json.dump(meta,open('meta.json','w'));print('roof',meta['yan']['roof_z'],'bot',meta['yan']['bot_z'],len(meta['yan']['prof']),meta['yan']['prof'][0],meta['yan']['prof'][-1])
