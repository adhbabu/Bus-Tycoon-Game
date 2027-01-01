# Instagram kapağı (1080x1920). Kullanım: python kapak.py KAREDIR CIKTI.jpg KAMERA KARE ZOOM KX KY LOGO_Y
#   KX,KY: kırpma merkezini kaydırır (-1..1, zoom>1 iken). LOGO_Y: logonun üst kenarı (piksel).
#   Profil ızgarası ortadaki 3:4 alanı gösterir (y 240-1680): logo ve otobüs bu alanın içinde kalmalı.
import sys,os,glob,cv2,numpy as np
D=os.path.dirname(os.path.abspath(__file__))+'/';sys.path.insert(0,D)
import post,montaj
from PIL import Image,ImageDraw,ImageFont
W,H=1080,1920
def kapak(KD,cikti,kam,kare,zoom=1.0,kx=0.0,ky=0.0,ly=1240):
    src=cv2.imread(os.path.join(KD,kam,f'{kam}_{int(kare):03d}.png'));h,w=src.shape[:2];s=max(W/w,H/h)*zoom
    cx=w/2+kx*(zoom-1)/zoom*w/2;cy=h/2+ky*(zoom-1)/zoom*h/2
    img=cv2.warpAffine(src,np.float32([[s,0,W/2-s*cx],[0,s,H/2-s*cy]]),(W,H),flags=cv2.INTER_LANCZOS4,borderMode=cv2.BORDER_REFLECT_101)
    img=post.post(img,W,H,seed=7).astype(np.float32)
    lg=Image.open(montaj.LOGO if os.path.exists(montaj.LOGO) else montaj.LOGO2).convert('RGBA');lw=900;lg=lg.resize((lw,int(lg.height*lw/lg.width)),Image.LANCZOS)
    y=np.arange(H,dtype=np.float32)[:,None,None];m=ly+lg.height/2+40
    img*=1-.62*np.exp(-((y-m)/(lg.height*.95))**2)                                   # logonun arkasına yumuşak koyu bant
    T=Image.fromarray(cv2.cvtColor(np.clip(img,0,255).astype(np.uint8),cv2.COLOR_BGR2RGB)).convert('RGBA');T.alpha_composite(lg,((W-lw)//2,int(ly)))
    dr=ImageDraw.Draw(T);fn=ImageFont.truetype(montaj.FONT,70);t='YAKINDA';ara=24
    gen=sum(dr.textlength(ch,font=fn) for ch in t)+ara*(len(t)-1);x=(W-gen)/2;yy=ly+lg.height+64
    dr.rectangle(((W-160)//2,yy-34,(W+160)//2,yy-29),fill=(255,255,255,210))
    for ch in t:
        dr.text((x+3,yy+3),ch,font=fn,fill=(0,0,0,150));dr.text((x,yy),ch,font=fn,fill=(255,194,60,255));x+=dr.textlength(ch,font=fn)+ara
    T.convert('RGB').save(cikti,quality=95);print('kapak:',cikti)
if __name__=='__main__':
    a=sys.argv[1:];kapak(a[0],a[1],a[2],a[3],*[float(v) for v in a[4:8]])
