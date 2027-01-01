import cv2,numpy as np
im=cv2.imread('yan2.jpg').astype(np.float32);b,g,r=im[...,0],im[...,1],im[...,2]
k=g-np.maximum(r,b)                      # yeşil fazlası
a=np.clip(1-(k-40)/90,0,1);a=cv2.GaussianBlur(a,(0,0),1.2);a=np.clip((a-.25)/.6,0,1)
g2=np.minimum(g,np.maximum(r,b)+ (g-np.maximum(r,b))*0.0+ 0*g);sp=(a<1)|(k>8)
im[...,1]=np.where(sp,np.minimum(g,(r*1.0+b*0)*0.78+b*.22+6),g)   # yeşil sızıntıyı bastır (sarı: g≈0.78r)
m=(a>.5).astype(np.uint8);n,l,st,_=cv2.connectedComponentsWithStats(m);big=1+st[1:,4].argmax();keep=cv2.dilate((l==big).astype(np.uint8),np.ones((9,9)));a*=keep
x,y,w,h=cv2.boundingRect((a>.5).astype(np.uint8));print('bbox',x,y,w,h)
out=np.dstack([im,a*255]).astype(np.uint8)[y:y+h,x:x+w];cv2.imwrite('plaka.png',out)
gr=cv2.cvtColor(out[...,:3],cv2.COLOR_BGR2GRAY);gs=cv2.resize(gr,None,fx=.25,fy=.25)
c=cv2.HoughCircles(cv2.medianBlur(gs,5),cv2.HOUGH_GRADIENT,1.2,80,param1=120,param2=40,minRadius=48,maxRadius=70)
print('teker',sorted([(round(cx*4),round(cy*4),round(rr*4)) for cx,cy,rr in c[0] if cy>gs.shape[0]*.7]))
cv2.imwrite('plaka_k.jpg',cv2.resize((out[...,:3]*(out[...,3:]/255)+(1-out[...,3:]/255)*np.array([200,60,200])).astype(np.uint8),None,fx=.25,fy=.25))
