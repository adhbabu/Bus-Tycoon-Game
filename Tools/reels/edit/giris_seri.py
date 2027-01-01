# 30 günlük serinin girişi: gece önden çekim, ağır çekimde (gerçek ara karelerle). Yazılar (logo, "Gün N") seri sayfasında üstüne gelir.
#   python giris_seri.py KAREDIR CIKTI.mp4 [KARE_SAYISI=84]
import sys,os,subprocess,cv2,numpy as np
D=os.path.dirname(os.path.abspath(__file__))+'/';sys.path.insert(0,D)
import post,montaj
W,H=1080,1920
def main(KD,cikti,n=84):
    d=montaj.tara(KD)['on'];hi=max(d);y=np.arange(H,dtype=np.float32)[:,None,None]
    ust=1-.50*np.clip((860-y)/700,0,1)**1.2                                           # yazıların okunması için üst kısım koyu
    ff=subprocess.Popen(['ffmpeg','-y','-loglevel','error','-f','rawvideo','-pix_fmt','bgr24','-s',f'{W}x{H}','-r','30','-i','-','-an',
        '-c:v','libx264','-preset','slow','-crf','19','-pix_fmt','yuv420p','-movflags','+faststart',cikti],stdin=subprocess.PIPE)
    for f in range(n):
        u=f/(n-1);src=montaj.kare_al(d,u*hi);h,w=src.shape[:2];z=1.08+.05*u;s=max(W/w,H/h)*z
        cx=w/2;cy=h/2-(z-1)/z*h/2                                                     # otobüs aşağıda kalsın, üstte yazıya yer açılsın
        img=cv2.warpAffine(src,np.float32([[s,0,W/2-s*cx],[0,s,H/2-s*cy]]),(W,H),flags=cv2.INTER_LANCZOS4,borderMode=cv2.BORDER_REFLECT_101)
        img=post.post(img,W,H,seed=f).astype(np.float32)*ust
        ff.stdin.write(np.clip(img,0,255).astype(np.uint8).tobytes())
    ff.stdin.close();ff.wait();print('giris:',cikti,n,'kare')
if __name__=='__main__':
    a=sys.argv[1:];main(a[0],a[1],int(a[2]) if len(a)>2 else 84)
