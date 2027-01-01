# Profil fotoğrafı (1080x1080, daire içinde güvenli). Kullanım: python pp.py KAREDIR CIKTI.jpg KAMERA KARE X0 Y0 KENAR [LOGO_Y LOGO_W]
#   X0,Y0,KENAR: kaynak karede kırpılacak karenin sol üst köşesi ve kenarı (piksel). LOGO_W=0 ise yazı konmaz.
import sys,os,cv2,numpy as np
D=os.path.dirname(os.path.abspath(__file__))+'/';sys.path.insert(0,D)
import post,montaj
from PIL import Image
N=1080
def pp(KD,cikti,kam,kare,x0,y0,kenar,ly=790,lw=560):
    src=cv2.imread(os.path.join(KD,kam,f'{kam}_{int(kare):03d}.png'));s=N/kenar
    tam=post.post(src,src.shape[1],src.shape[0],seed=7)                              # renk ayarı tam karede, sonra kırp
    img=cv2.warpAffine(tam,np.float32([[s,0,-s*x0],[0,s,-s*y0]]),(N,N),flags=cv2.INTER_LANCZOS4,borderMode=cv2.BORDER_REFLECT_101).astype(np.float32)
    y,x=np.mgrid[:N,:N].astype(np.float32);r=np.hypot(x-N/2,y-N/2)/(N/2)
    img*=(1-.45*np.clip((r-.62)/.5,0,1)**1.6)[...,None]                              # daire kenarına doğru kararma
    T=Image.fromarray(cv2.cvtColor(np.clip(img,0,255).astype(np.uint8),cv2.COLOR_BGR2RGB)).convert('RGBA')
    if lw>0:
        lg=Image.open(montaj.LOGO if os.path.exists(montaj.LOGO) else montaj.LOGO2).convert('RGBA');lw=int(lw);lg=lg.resize((lw,int(lg.height*lw/lg.width)),Image.LANCZOS)
        a=np.array(T).astype(np.float32);m=ly+lg.height/2;a[...,:3]*=(1-.6*np.exp(-((y-m)/(lg.height*.9))**2))[...,None]
        T=Image.fromarray(a.astype(np.uint8));T.alpha_composite(lg,((N-lw)//2,int(ly)))
    T.convert('RGB').save(cikti,quality=96);print('pp:',cikti)
if __name__=='__main__':
    a=sys.argv[1:];pp(a[0],a[1],a[2],a[3],*[float(v) for v in a[4:]])
