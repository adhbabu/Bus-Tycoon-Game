# Gerçek kamera görünümü, net: düzey + yerel kontrast (pus giderme), keskinlik, ölçülü bloom/hale, renk, vinyet, ince kum
import cv2,numpy as np
_H={}
def _mercek(W,H):
    if (W,H) not in _H:
        y,x=np.mgrid[:H,:W].astype(np.float32);m=[]
        for s in(1.0009,.9991):m.append(((x-W/2)*s+W/2,(y-H/2)*s+H/2))            # B,R: kenarda ~1 piksel renk sapması (G'ye dokunulmaz: netlik kalır)
        vg=1-.20*np.clip((((x-W/2)/(W*.78))**2+((y-H/2)/(H*.72))**2),0,1)**1.3
        _H[(W,H)]=(m,vg[...,None])
    return _H[(W,H)]
L=np.array([.114,.587,.299],np.float32)
def post(i,W=1080,H=1920,seed=0):
    if i.shape[1]!=W or i.shape[0]!=H:i=cv2.resize(i,(W,H),interpolation=cv2.INTER_LANCZOS4)
    m,vg=_mercek(W,H)
    i=np.dstack([cv2.remap(i[...,0],m[0][0],m[0][1],cv2.INTER_CUBIC,borderMode=cv2.BORDER_REFLECT_101),i[...,1],
                 cv2.remap(i[...,2],m[1][0],m[1][1],cv2.INTER_CUBIC,borderMode=cv2.BORDER_REFLECT_101)]).astype(np.float32)/255
    i=np.clip((i-.020)/.980,0,1)                                                 # siyah noktası: pus perdesini kaldır
    lum=(i@L)[...,None];q=cv2.resize(lum,(W//4,H//4),interpolation=cv2.INTER_AREA)
    yk=lum-cv2.resize(cv2.GaussianBlur(q,(0,0),14),(W,H))[...,None]              # yerel kontrast (geniş yarıçap): pus giderir, derinlik verir
    i=i+yk*.30*(1-np.clip((lum-.75)/.25,0,1))
    i=np.clip(i+.60*(i-cv2.GaussianBlur(i,(0,0),1.0)),0,1)                       # keskinlik
    l=i.max(2,keepdims=True);h=i*np.clip((l-.82)/.16,0,1)                        # bloom: yalnız gerçekten parlak ışıklar, dar
    sm=cv2.resize(h,(W//4,H//4),interpolation=cv2.INTER_AREA);g=sum(cv2.GaussianBlur(sm,(0,0),s)*w for s,w in((2.0,.26),(6,.16),(18,.07)))
    st=cv2.GaussianBlur(sm,(0,0),sigmaX=30,sigmaY=.8)*.07
    hl=cv2.GaussianBlur(sm,(0,0),4).max(2,keepdims=True)*np.array([.01,.04,.12],np.float32)
    i=1-(1-i)*(1-np.clip(cv2.resize(g+st+hl,(W,H)),0,1))
    lum=(i@L)[...,None]                                                          # grade: gölgeler hafif soğuk, ışıklar sıcak
    i=i+(1-lum)**2*np.array([.016,.006,-.008],np.float32)+lum**1.5*np.array([-.03,.006,.034],np.float32)
    i=(i-.5)*1.10+.5;i=lum+(i-lum)*1.10
    i=np.clip(i,0,None);i=i/(1+.10*i**3)*1.10                                    # parlaklarda yumuşak diz
    i*=vg
    r=np.random.default_rng(seed);lum=np.clip((i@L)[...,None],0,1)
    n=r.normal(0,1,(H,W,1)).astype(np.float32)                                   # ince sensör kumu (gölgede biraz daha çok)
    i=i+n*.010*(.4+.6*(1-lum)**1.5)
    return (np.clip(i,0,1)*255).astype(np.uint8)
if __name__=='__main__':
    import sys;cv2.imwrite(sys.argv[2],post(cv2.imread(sys.argv[1])),[1,93])
