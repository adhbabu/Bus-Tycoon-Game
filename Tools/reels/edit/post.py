# bloom + renk (color grading) + vinyet + gren
import cv2,numpy as np
def post(i,W=1080,H=1920,seed=0):
    i=cv2.resize(i,(W,H),interpolation=cv2.INTER_LANCZOS4).astype(np.float32)/255
    i=np.clip(i+.35*(i-cv2.GaussianBlur(i,(0,0),1.3)),0,1)                       # keskinlik
    l=i.max(2,keepdims=True);h=i*np.clip((l-.72)/.25,0,1)                        # bloom
    sm=cv2.resize(h,(W//4,H//4),interpolation=cv2.INTER_AREA);g=sum(cv2.GaussianBlur(sm,(0,0),s)*w for s,w in((3,.45),(9,.5),(26,.55)))
    st=cv2.GaussianBlur(sm,(0,0),sigmaX=40,sigmaY=.8)*.35                        # yatay ışık çizgisi (anamorfik)
    i=1-(1-i)*(1-np.clip(cv2.resize(g+st,(W,H)),0,1))
    lum=(i@np.array([.114,.587,.299],np.float32))[...,None]                      # grade: gölgeler petrol mavisi, ışıklar turuncu
    i=i+(1-lum)**2*np.array([.035,.012,-.02],np.float32)+lum**1.5*np.array([-.05,.01,.055],np.float32)
    i=(i-.5)*1.12+.5;i=lum+(i-lum)*1.15;i=np.clip(i,0,1)**.96
    y,x=np.mgrid[:H,:W].astype(np.float32);v=1-.42*np.clip((((x-W/2)/(W*.78))**2+((y-H/2)/(H*.72))**2),0,1)**1.3;i*=v[...,None]
    n=np.random.default_rng(seed).normal(0,.014,(H//2,W//2,1)).astype(np.float32);i+=cv2.resize(n,(W,H))[...,None]
    return (np.clip(i,0,1)*255).astype(np.uint8)
if __name__=='__main__':
    import sys;cv2.imwrite(sys.argv[2],post(cv2.imread(sys.argv[1])),[1,93])
