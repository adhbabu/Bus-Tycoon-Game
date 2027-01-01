# Gerçek kamera görünümü: mercek bozulması + renk sapması, bloom, hale, renk (grade), vinyet, sensör kumu
import cv2,numpy as np
_H={}
def _mercek(W,H):
    if (W,H) not in _H:
        y,x=np.mgrid[:H,:W].astype(np.float32);u=(x-W/2)/(H/2);v=(y-H/2)/(H/2);r2=u*u+v*v;m=[]
        for k,s in((-.020,1.0016),(-.020,1.0),(-.020,.9984)):           # B,G,R: hafif fıçı bozulması + kenarda renk sapması
            f=(1+k*r2)*s/(1+k*1.3);m.append((u*f*(H/2)+W/2,v*f*(H/2)+H/2))
        vg=1-.30*np.clip((((x-W/2)/(W*.78))**2+((y-H/2)/(H*.72))**2),0,1)**1.3
        _H[(W,H)]=(m,vg[...,None])
    return _H[(W,H)]
def post(i,W=1080,H=1920,seed=0):
    i=cv2.resize(i,(W,H),interpolation=cv2.INTER_LANCZOS4);m,vg=_mercek(W,H)
    i=np.dstack([cv2.remap(i[...,c],m[c][0],m[c][1],cv2.INTER_LINEAR,borderMode=cv2.BORDER_REFLECT_101) for c in range(3)]).astype(np.float32)/255
    i=np.clip(i+.16*(i-cv2.GaussianBlur(i,(0,0),1.2)),0,1)                       # ölçülü keskinlik (kamera içi)
    l=i.max(2,keepdims=True);h=i*np.clip((l-.70)/.25,0,1)                        # bloom
    sm=cv2.resize(h,(W//4,H//4),interpolation=cv2.INTER_AREA);g=sum(cv2.GaussianBlur(sm,(0,0),s)*w for s,w in((2.5,.40),(8,.42),(24,.45)))
    st=cv2.GaussianBlur(sm,(0,0),sigmaX=34,sigmaY=.8)*.16                        # ışıklarda ince yatay çizgi
    hl=cv2.GaussianBlur(sm,(0,0),5).max(2,keepdims=True)*np.array([.02,.10,.30],np.float32)      # hale: parlak ışıkların çevresinde kızıl sızma
    i=1-(1-i)*(1-np.clip(cv2.resize(g+st+hl,(W,H)),0,1))
    lum=(i@np.array([.114,.587,.299],np.float32))[...,None]                      # grade: gölgeler hafif soğuk, ışıklar sıcak
    i=i+(1-lum)**2*np.array([.026,.010,-.012],np.float32)+lum**1.5*np.array([-.035,.008,.04],np.float32)
    i=(i-.5)*1.05+.5;i=lum+(i-lum)*1.04
    i=np.clip(i,0,None);i=i/(1+.10*i**3)*1.10                                    # parlaklarda yumuşak diz
    i=.018*np.array([1.08,1.0,.94],np.float32)+i*(1-.018)                        # siyahlar tam sıfır değil (gerçek sensör)
    i*=vg
    r=np.random.default_rng(seed);lum=np.clip((i@np.array([.114,.587,.299],np.float32))[...,None],0,1)
    n=cv2.GaussianBlur(r.normal(0,1,(H,W,1)).astype(np.float32),(0,0),.7)[...,None]*2.0          # ince ışıklılık kumu (gölgede daha çok)
    c=cv2.resize(r.normal(0,1,(H//3,W//3,3)).astype(np.float32),(W,H),interpolation=cv2.INTER_CUBIC)   # iri renk kumu
    i=i+(n*.021+c*.008)*(.35+.65*(1-lum)**1.5)
    return (np.clip(i,0,1)*255).astype(np.uint8)
if __name__=='__main__':
    import sys;cv2.imwrite(sys.argv[2],post(cv2.imread(sys.argv[1])),[1,93])
