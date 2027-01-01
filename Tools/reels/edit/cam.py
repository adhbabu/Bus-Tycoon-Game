# karartma cam + boya düzleştirme (fotoğraftaki hazır ışık/gölgeyi sil) + ışık haritaları
import cv2,numpy as np,json
M=json.load(open('meta.json'));GL=np.array([30,24,20],np.float32)
def paint_flat(bgr,valid,TY,TR):
    hsv=cv2.cvtColor(bgr,cv2.COLOR_BGR2HSV).astype(np.float32);Hh,S,V=hsv[...,0],hsv[...,1],hsv[...,2]
    L=cv2.cvtColor(bgr,cv2.COLOR_BGR2GRAY).astype(np.float32);out=bgr.astype(np.float32).copy()
    for msk,T in(((Hh>11)&(Hh<34)&(S>120)&(V>70)&valid,TY),(((Hh<9)|(Hh>172))&(S>110)&(V>110)&valid,TR)):
        m=msk.astype(np.float32);den=cv2.GaussianBlur(m,(0,0),28)+1e-3;lo=cv2.GaussianBlur(L*m,(0,0),28)/den
        d=np.clip(L/np.maximum(lo,1),.45,1.18)[...,None];col=np.clip(T[None,None,:]*d,0,255)
        a=cv2.GaussianBlur(m,(0,0),1.2)[...,None]*m[...,None];out=out*(1-a)+col*a
    return out
def hull(m):
    c,_=cv2.findContours(m,cv2.RETR_EXTERNAL,cv2.CHAIN_APPROX_SIMPLE);c=max(c,key=cv2.contourArea);o=np.zeros_like(m);cv2.fillConvexPoly(o,cv2.convexHull(c),1);return o
def colmask(bgr,region):
    hsv=cv2.cvtColor(bgr,cv2.COLOR_BGR2HSV).astype(np.float32);S=hsv[...,1]/255;V=hsv[...,2]/255
    m=(region&((S<.45)|(V<.3))).astype(np.uint8);m=cv2.morphologyEx(m,cv2.MORPH_OPEN,np.ones((5,5),np.uint8));m=cv2.morphologyEx(m,cv2.MORPH_CLOSE,np.ones((41,41),np.uint8))
    n,l,st,_=cv2.connectedComponentsWithStats(m);return (l==1+st[1:,4].argmax()).astype(np.uint8)
def bleed(bgr,valid,er=9):
    v=cv2.erode(valid.astype(np.uint8),np.ones((er,er),np.uint8));d,lab=cv2.distanceTransformWithLabels(1-v,cv2.DIST_L2,3,labelType=cv2.DIST_LABEL_PIXEL)
    lut=np.zeros((lab.max()+1,3),np.float32);lut[lab[v>0]]=np.asarray(bgr,np.float32)[v>0];return lut[lab]
def finish(bgr,m,name,valid=None):
    if valid is not None:bgr=bleed(bgr,valid)
    a=cv2.GaussianBlur(m.astype(np.float32),(0,0),1.4)[...,None];out=bgr*(1-a)+GL*a;cv2.imwrite(name,np.dstack([out,a*255]).astype(np.uint8))
# ---- yan ----
p=cv2.imread('plaka.png',cv2.IMREAD_UNCHANGED);bgr=p[...,:3];IH,IW=p.shape[:2];yy,xx=np.mgrid[:IH,:IW];val=p[...,3]>200
hsv=cv2.cvtColor(bgr,cv2.COLOR_BGR2HSV);sel=val&(yy>680)&(yy<800)&(xx>600)&(xx<3600)&(hsv[...,0]>14)&(hsv[...,0]<32)&(hsv[...,1]>150)
TY=np.array([30,163,236],np.float32);selr=val&((hsv[...,0]<8)|(hsv[...,0]>173))&(hsv[...,1]>130)&(hsv[...,2]>150);TR=np.median(bgr[selr],0).astype(np.float32);print('TY',TY,'TR',TR)
m=colmask(bgr,val&(yy<IH-1.9*486)&(xx<3950));m[:,3900:]=0
poly=np.array([(3890,150),(4760,150),(4900,165),(5050,200),(5125,240),(5205,300),(5245,420),(5272,600),(5292,800),(5308,1025),(5100,945),(4900,865),(4700,785),(4500,706),(4300,657),(4000,636),(3890,636)],np.int32);cv2.fillPoly(m,[poly],1)
# ön direk: aynayı boyadan sil
pil=(xx>np.interp(yy,[240,300,420,600,800,1025],[5125,5205,5245,5272,5292,5308]))&(yy>215)&(yy<1040)&val;b2=bgr.astype(np.float32).copy();b2[pil]=TY
flat=paint_flat(b2.astype(np.uint8),val,TY,TR)
# uç sütunlar (köşe dönüşü): cam ve şerit dışında düz boya
zc=(~(m>0))&val&((xx<70)|(xx>5335))&(yy>150)&(yy<1600);hs2=cv2.cvtColor(flat.astype(np.uint8),cv2.COLOR_BGR2HSV);zc&=~(((hs2[...,0]<9)|(hs2[...,0]>172))&(hs2[...,1]>110));flat[zc]=TY
# cam birleşim çizgileri (mat siyah conta): alfa düşer -> mat
mj=m.astype(np.float32)
for xj in(900,1690,2476,2872,3600,4300,4745):mj[:,xj-6:xj+7]*=.25
flat_a=cv2.GaussianBlur(mj,(0,0),1.4)
fb=bleed(flat,val);g3=(m>0)[...,None];out=np.where(g3,GL[None,None,:]*(.4+.6*flat_a[...,None]),fb);a1=cv2.GaussianBlur(m.astype(np.float32),(0,0),1.4)[...,None];out=fb*(1-a1)+out*a1
cv2.imwrite('plaka_g.png',np.dstack([out,flat_a[...,None]*255]).astype(np.uint8))
M['sari']=[float((c/255)**2.2) for c in TY[::-1]]
# ---- ön / arka ----
for name,f0,f1 in(('on',.045,.66),('arka',.03,.40)):
    q=M[name];im=cv2.imread(name+'_k.png',cv2.IMREAD_UNCHANGED);bgr=im[...,:3];h,w=im.shape[:2];yy,xx=np.mgrid[:h,:w];val=im[...,3]>200;hh=q['yb']-q['yt']
    reg=val&(yy>q['yt']+f0*hh)&(yy<q['yt']+f1*hh)&(xx>q['x0']+8)&(xx<q['x1']-8);m=colmask(bgr,reg)
    m=(cv2.GaussianBlur(hull(m).astype(np.float32),(0,0),14)>.5).astype(np.uint8)
    hsv=cv2.cvtColor(bgr,cv2.COLOR_BGR2HSV).astype(np.float32);S=hsv[...,1]/255;V=hsv[...,2]/255;Hh=hsv[...,0]
    if name=='on':e=(V>.8)&(S<.3)&(yy>q['yt']+.66*hh)&(yy<q['yt']+.86*hh)&val
    else:e=(V>.62)&(S>.45)&((Hh<8)|(Hh>172))&(yy>q['yt']+.6*hh)&((xx<q['x0']+.14*(q['x1']-q['x0']))|(xx>q['x1']-.14*(q['x1']-q['x0'])))&val
    cv2.imwrite(name+'_e.png',(cv2.GaussianBlur(e.astype(np.float32),(0,0),1.5)*255).astype(np.uint8))
    finish(paint_flat(bgr,val,TY,TR),m,name+'_g.png',val)
json.dump(M,open('meta.json','w'))
def prev(f,s):
    i=cv2.imread(f,cv2.IMREAD_UNCHANGED);return cv2.resize(i[...,:3],None,fx=s,fy=s)
a=prev('plaka_g.png',.25);c=np.zeros((a.shape[0]+400,a.shape[1],3),np.uint8);c[:a.shape[0]]=a
for i,f in enumerate(('on_g.png','arka_g.png')):c[a.shape[0]:,350*i:350*i+350]=cv2.resize(prev(f,.25),(350,400))
for i,f in enumerate(('on_e.png','arka_e.png')):c[a.shape[0]:,700+350*i:1050+350*i]=cv2.resize(cv2.imread(f),(350,400))
cv2.imwrite('cam_k.jpg',c)
