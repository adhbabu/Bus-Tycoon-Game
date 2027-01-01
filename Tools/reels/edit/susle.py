# Otobüs süslemeleri: kaplama dokularına yazı/şerit işler. Çıktı: plaka_s.png (yakın yan), plaka_t.png (öbür yan), on_s/arka_s (+_es ışık), pacalik.png, etek.png, plakano.png
import numpy as np,cv2,os,sys
from PIL import Image,ImageDraw,ImageFont,ImageFilter
D=os.path.dirname(os.path.abspath(__file__))+os.sep;F=sys.argv[1] if len(sys.argv)>1 else D+'font/'
KROM=(228,231,236);KIRMIZI=(207,67,48);SIYAH=(16,16,18);MAVI=(30,90,220)
def fnt(ad,h):return [ImageFont.truetype(F+f'{ad}-latin-400-normal.ttf',h),ImageFont.truetype(F+f'{ad}-latin-ext-400-normal.ttf',h)]
def yazi(t,ad,h,renk=KROM,kenar=SIYAH,kk=.05,golge=None,egim=0,ara=0):
    ff=fnt(ad,h);adv=[];x=0
    for c in t:
        f=ff[0] if ff[0].getmask(c).getbbox() or c==' ' else ff[1]
        if c in 'İŞşĞğ':f=ff[1]
        adv.append((c,f,x));x+=f.getlength(c)+ara
    p=int(h*.5);w=int(x)+2*p;H=int(h*1.6)+2*p;m=Image.new('L',(w,H),0);d=ImageDraw.Draw(m)
    for c,f,xx in adv:d.text((p+xx,p),c,font=f,fill=255)
    if egim:m=m.transform(m.size,Image.AFFINE,(1,egim,-egim*H/2,0,1,0),Image.BICUBIC)
    a=np.asarray(m,float)/255;k=max(1,int(h*kk));ko=cv2.dilate(a,cv2.getStructuringElement(cv2.MORPH_ELLIPSE,(2*k+1,2*k+1)))
    out=np.zeros((H,w,4),float)
    if golge:
        s=int(h*.07);g=np.roll(np.roll(ko,s,0),s,1);out[...,:3]=golge;out[...,3]=g
    for col,al in((kenar,ko),(renk,a)):
        if col is None:continue
        out[...,:3]=out[...,:3]*(1-al[...,None])+np.array(col)*al[...,None];out[...,3]=np.maximum(out[...,3],al)
    # krom yazıya hafif dikey parlaklık geçişi (kabartma hissi)
    ys=np.nonzero(out[...,3].max(1)>.05)[0];xs=np.nonzero(out[...,3].max(0)>.05)[0]
    return out[ys[0]:ys[-1]+1,xs[0]:xs[-1]+1]
def koy(im,dec,cx,cy,ters=False,don=0,w=None):
    if w:
        s=w/dec.shape[1];dec=cv2.resize(dec,None,fx=s,fy=s,interpolation=cv2.INTER_AREA)
    if don:
        h,ww=dec.shape[:2];M=cv2.getRotationMatrix2D((ww/2,h/2),don,1);c,s=abs(M[0,0]),abs(M[0,1]);nw,nh=int(h*s+ww*c),int(h*c+ww*s);M[0,2]+=nw/2-ww/2;M[1,2]+=nh/2-h/2;dec=cv2.warpAffine(dec,M,(nw,nh))
    if ters:dec=dec[:,::-1]
    h,ww=dec.shape[:2];x0,y0=int(cx-ww/2),int(cy-h/2);a=dec[...,3:4]
    r=im[y0:y0+h,x0:x0+ww];r[...,:3]=r[...,:3]*(1-a)+dec[...,:3]*a;r[...,3:4]=r[...,3:4]*(1-a)      # yazı olan yer cam değil
def oku(f):
    im=cv2.cvtColor(cv2.imread(D+f,cv2.IMREAD_UNCHANGED),cv2.COLOR_BGRA2RGBA).astype(float);im[...,3]/=255;return im
def yaz(f,im):
    o=im.copy();o[...,3]*=255;cv2.imwrite(D+f,cv2.cvtColor(np.clip(o,0,255).astype(np.uint8),cv2.COLOR_RGBA2BGRA))
def nazar(r):
    n=np.zeros((2*r,2*r,4),float);yy,xx=np.mgrid[:2*r,:2*r];dd=np.hypot(xx-r,yy-r)/r
    for lim,c in((1,(20,50,190)),(.7,(240,240,240)),(.45,(90,190,240)),(.2,(10,10,20))):n[dd<lim,:3]=c;n[dd<lim,3]=1
    return n
# ---------------- YAN: yalnız ADH TURİZM (gövdede, sol/arka bölümde) ----------------
def yan(ters):
    im=oku('plaka_g.png');koy(im,yazi('ADH TURİZM','racing-sans-one',300,renk=(255,255,255),golge=KIRMIZI,kk=.045),1830,760,ters,w=960);return im
yaz('plaka_s.png',yan(False));yaz('plaka_t.png',yan(True))
# ---------------- ARKA: Maşallah (arka camda) ----------------
im=oku('arka_g.png');koy(im,yazi('Maşallah','kaushan-script',260,renk=(255,255,255),kenar=None),668,340,w=720);yaz('arka_s.png',im)
# ---------------- ÖN: Allah Korusun (ön cam üstünde) ----------------
im=oku('on_g.png');koy(im,yazi('Allah Korusun','pirata-one',260,renk=(255,255,255),kenar=None),710,235,w=760);yaz('on_s.png',im)
# ---------------- PAÇALIKLAR (teker arkası lastik çamurluk) ----------------
def lastik(w,h):
    im=np.zeros((h,w,4),float);im[...,:3]=(14,14,15)
    for y in range(0,h,9):im[y:y+2,:,:3]=(9,9,10)
    return im
p=lastik(512,640);koy(p,yazi('ADH','racing-sans-one',200,kenar=None),256,215,w=400);koy(p,yazi('Maşallah','kaushan-script',160,kenar=None),256,410,w=400)
p[560:612,30:482,:3]=KROM
for x in(70,256,442):cv2.circle(p,(x,586),17,(220,20,15,0),-1)
cv2.imwrite(D+'pacalik.png',cv2.cvtColor(p[...,:3].astype(np.uint8),cv2.COLOR_RGB2BGR))
p=lastik(2560,320);koy(p,yazi('ADH TURİZM','racing-sans-one',200,kenar=None),1280,128,w=900)
p[250:296,40:2520,:3]=KROM
for x in range(120,2500,230):cv2.circle(p,(x,273),15,(220,20,15,0),-1)
cv2.imwrite(D+'etek.png',cv2.cvtColor(p[...,:3].astype(np.uint8),cv2.COLOR_RGB2BGR))
print('tamam')
