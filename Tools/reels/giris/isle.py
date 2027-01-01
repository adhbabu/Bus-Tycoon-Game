# ışık parlaması + 1080x1920'ye büyütme
import cv2,glob,numpy as np,os,sys
os.makedirs('kare',exist_ok=True)
for f in sorted(glob.glob(sys.argv[1]+'/k*.png')):
    i=cv2.resize(cv2.imread(f),(1080,1920),interpolation=cv2.INTER_LANCZOS4).astype(np.float32)
    h=np.clip(i-170,0,85)*(i.max(2,keepdims=True)>205);g=sum(cv2.GaussianBlur(h,(0,0),s)*w for s,w in((10,.5),(34,.6)))
    o=i+g;o=o+.25*(o-cv2.GaussianBlur(o,(0,0),1.6));cv2.imwrite('kare/'+os.path.basename(f)[:-4]+'.jpg',np.clip(o,0,255).astype(np.uint8),[1,94])
