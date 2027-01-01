# Müziğe göre kurgu. Kullanım: python montaj.py KAREDIR KLASOR [--plan] [--isci 3] [--bas K --son K]
#   KAREDIR/<kamera>/<kamera>_NNN.png (720x1280, 30 fps)  ->  KLASOR/edit-muzikli.mp4 + edit-sessiz.mp4 (1080x1920)
#   --plan : yalnız her kameradan hangi karelerin gerektiğini yazar (render planı)
import sys,os,re,glob,math,subprocess,functools
import numpy as np
D=os.path.dirname(os.path.abspath(__file__))+'/'
FPS=30;W,H=1080,1920
SARKI=D+'s.mp3';T0=116.40;SURE=17.5                      # şarkıda başlangıç (sn), video süresi (sn)
LOGO='/home/user/Bus-Tycoon-Game/Tools/reels/assets/yazi.webp';LOGO2=D+'yazi.webp'
FONT=next((f for f in ('/usr/share/fonts/opentype/inter/Inter-ExtraBold.otf',r'C:\Windows\Fonts\segoeuib.ttf',r'C:\Windows\Fonts\arialbd.ttf') if os.path.exists(f)),'arial.ttf')
VURUS=[116.36,116.98,117.61,118.24,118.89,119.51,120.14,120.77,121.39,122.04,122.76,123.32,123.92,124.55,125.20,125.83,126.46,
       127.08,127.78,128.36,128.99,129.61,130.24,130.87,131.52,132.14,132.82,133.40,134.03,134.68,135.30,135.93,136.56]
DROP=8                                                   # VURUS[8]=121.39 -> 4.99 sn
KAMERALAR=['iz','yan','arka','teker','on','ust']
# ---------------------------------------------------------------------------------------------------------------
# EDL: (başlangıç_vuruş_indeksi, kamera, kaynak_başlangıç_karesi, hız, zoom0, zoom1, efektler)
#   çekim bir sonraki satırın vuruşuna kadar sürer; son satır video sonuna kadar.
#   efektler: 'koyu' gerilim tonu | 'serit' sinema şeridi | 'kararma' sonda siyaha iner | 'flas' kesmede beyaz parlama
#             'drop' büyük flaş+sarsıntı | 'punch' her vuruşta zoom vuruşu+sarsıntı | 'rgb' renk kayması | 'son' kapanış (logo+YAKINDA)
#             'kx=-0.3' / 'ky=0.2' kırpma merkezini kaydırır (zoom>1 iken; -1..1)
EDL=[
 ( 0,'on',    0, .5,1.00,1.09,'koyu serit'),
 ( 2,'teker', 0, .5,1.06,1.16,'koyu serit'),
 ( 4,'ust',   0, .5,1.00,1.10,'koyu serit'),
 ( 6,'on',   22, .5,1.30,1.38,'koyu serit ky=0.15'),
 ( 7,'teker',24, .6,1.32,1.50,'koyu serit kararma kx=0.2'),
 ( 8,'iz',    0,.97,1.00,1.00,'drop punch rgb'),          # DROP: yandan takip, 4 vuruş kesintisiz
 (12,'yan',   0,1.0,1.00,1.05,'punch flas'),
 (14,'arka',  0,1.0,1.00,1.00,'punch'),
 (15,'teker',36,1.0,1.00,1.00,'punch rgb'),
 (16,'arka', 20,1.0,1.14,1.02,'punch flas'),
 (18,'ust',  20,1.0,1.00,1.00,'punch'),
 (19,'yan',  40,1.0,1.28,1.22,'punch rgb ky=0.25'),
 (20,'iz',   30,1.0,1.22,1.10,'punch flas ky=0.2'),
 (22,'on',   12,1.0,1.05,1.00,'punch'),
 (23,'arka', 40,1.0,1.32,1.26,'punch rgb kx=0.15 ky=0.1'),
 (24,'ust',  36,1.0,1.12,1.04,'punch flas'),
 (25,'yan',  20, .5,1.00,1.06,'son'),
]
# ---------------------------------------------------------------------------------------------------------------
NF=int(round(SURE*FPS))
def vk(i): return max(0,int(round((VURUS[i]-T0)*FPS)))   # vuruş -> kare
VK=[vk(i) for i in range(len(VURUS)) if vk(i)<NF]
def cekimler():
    o=[]
    for j,(b,kam,s0,hiz,z0,z1,fx) in enumerate(EDL):
        f0=vk(b);f1=vk(EDL[j+1][0]) if j+1<len(EDL) else NF
        opt={};bay=set()
        for t in fx.split():
            if '=' in t:k,v=t.split('=');opt[k]=float(v)
            else:bay.add(t)
        o.append(dict(f0=f0,f1=f1,kam=kam,s0=s0,hiz=hiz,z0=z0,z1=z1,fx=bay,opt=opt,no=j))
    return o
def kaynak(c,f):                                         # çıktı karesi -> kaynak kare konumu (yavaş çekimde kesirli, yoksa tam kare)
    h=c['hiz'];k=f-c['f0']
    if h<.75:return c['s0']+k*h
    if h>=1:return c['s0']+k*h
    d=int(round((1-h)*(c['f1']-c['f0'])))               # eksik kare sayısı: vuruş anlarında birer kare tutulur (zoom vuruşu gizler)
    return c['s0']+k-min(d,sum(1 for v in VK if c['f0']<v<=f))
def plan(C):
    ar={}
    for c in C:
        a=int(math.floor(kaynak(c,c['f0'])));b=int(math.ceil(kaynak(c,c['f1']-1)));ar.setdefault(c['kam'],[]).append((a,b))
    top=0;satir=[]
    for k in KAMERALAR:
        if k not in ar:continue
        s=sorted(ar[k]);bir=[list(s[0])]
        for a,b in s[1:]:
            if a<=bir[-1][1]+1:bir[-1][1]=max(bir[-1][1],b)
            else:bir.append([a,b])
        n=sum(b-a+1 for a,b in bir);top+=n;satir.append((k,bir,n,s))
    return satir,top
# ---------- kaynak kareler ----------
def tara(KD):
    var={}
    for k in KAMERALAR:
        d={}
        for p in glob.glob(os.path.join(KD,k,'*.png')):
            m=re.search(r'_(\d+)\.png$',p)
            if m:d[int(m.group(1))]=p
        if d:var[k]=d
    return var
@functools.lru_cache(maxsize=6)
def oku(p):
    import cv2
    i=cv2.imread(p,cv2.IMREAD_COLOR)
    if i is None:raise SystemExit('okunamadı: '+p)
    return i
def kare_al(d,x):                                        # kesirli konumda kare (iki kareyi harmanla)
    import cv2
    ks=sorted(d);lo,hi=ks[0],ks[-1];x=min(max(x,lo),hi);a=int(math.floor(x));t=x-a
    def en(n):
        return d[n] if n in d else d[min(ks,key=lambda q:abs(q-n))]
    pa=en(a);pb=en(min(a+1,hi));A=oku(pa)
    if t<.04 or pa==pb:return A
    B=oku(pb)
    if t>.96:return B
    fa,fb,mx,my=akis(pa,pb)                              # gerçek ara kare: iki kareyi hareket yönünde kaydırıp birleştir
    Aw=cv2.remap(A,mx-t*fa[...,0],my-t*fa[...,1],cv2.INTER_LINEAR,borderMode=cv2.BORDER_REPLICATE)
    Bw=cv2.remap(B,mx-(1-t)*fb[...,0],my-(1-t)*fb[...,1],cv2.INTER_LINEAR,borderMode=cv2.BORDER_REPLICATE)
    return cv2.addWeighted(Aw,1-t,Bw,t,0)
@functools.lru_cache(maxsize=4)
def akis(pa,pb):                                         # iki kare arası hareket alanı (iki yönde), yarı çözünürlükte hesaplanır
    import cv2
    A=oku(pa);B=oku(pb);h,w=A.shape[:2];ga=cv2.resize(cv2.cvtColor(A,cv2.COLOR_BGR2GRAY),(w//2,h//2),interpolation=cv2.INTER_AREA);gb=cv2.resize(cv2.cvtColor(B,cv2.COLOR_BGR2GRAY),(w//2,h//2),interpolation=cv2.INTER_AREA)
    ga=cv2.createCLAHE(3.0,(8,8)).apply(ga);gb=cv2.createCLAHE(3.0,(8,8)).apply(gb)                # gece karesinde karanlık bölgeler de izlenebilsin
    d=cv2.DISOpticalFlow_create(cv2.DISOPTICAL_FLOW_PRESET_MEDIUM);d.setFinestScale(1)
    fa=cv2.resize(d.calc(ga,gb,None),(w,h))*2;fb=cv2.resize(d.calc(gb,ga,None),(w,h))*2
    fa=cv2.GaussianBlur(fa,(0,0),3);fb=cv2.GaussianBlur(fb,(0,0),3);my,mx=np.mgrid[:h,:w].astype(np.float32)
    return fa,fb,mx,my
# ---------- efekt yardımcıları ----------
def gurultu(f,k):                                        # yumuşak sözde-rastgele [-1,1]
    return math.sin(f*1.93+k*12.7)*.6+math.sin(f*3.71+k*5.1)*.4
def son_vurus(f):
    p=[v for v in VK if v<=f];return (f-p[-1])/FPS if p else 9
_uc={}
def uc_kart():
    import cv2
    from PIL import Image,ImageDraw,ImageFont
    if 'l' not in _uc:
        lg=Image.open(LOGO if os.path.exists(LOGO) else LOGO2).convert('RGBA');w=820;lg=lg.resize((w,int(lg.height*w/lg.width)),Image.LANCZOS)
        T=Image.new('RGBA',(W,H),(0,0,0,0));T.paste(lg,((W-w)//2,760),lg);_uc['l']=np.array(T).astype(np.float32)/255
        Y=Image.new('RGBA',(W,H),(0,0,0,0));dr=ImageDraw.Draw(Y);fn=ImageFont.truetype(FONT,64);s='YAKINDA';ara=22
        gen=sum(dr.textlength(ch,font=fn) for ch in s)+ara*(len(s)-1);x=(W-gen)/2;y=760+lg.height+70
        for ch in s:
            dr.text((x,y),ch,font=fn,fill=(255,194,60,255));x+=dr.textlength(ch,font=fn)+ara
        dr.rectangle(((W-150)//2,y-34,(W+150)//2,y-29),fill=(255,255,255,200));_uc['y']=np.array(Y).astype(np.float32)/255
    return _uc['l'],_uc['y']
def bindir(img,kat,a,s=1.0):                             # RGBA katmanı (float) BGR uint8 üstüne; s: merkezden ölçek
    import cv2
    if a<=0:return img
    if abs(s-1)>1e-3:
        M=np.float32([[s,0,(1-s)*W/2],[0,s,(1-s)*H*.45]]);kat=cv2.warpAffine(kat,M,(W,H),flags=cv2.INTER_LINEAR)
    al=kat[...,3:4]*a;return (img*(1-al)+kat[...,2::-1]*255*al).astype(np.uint8)
# ---------- tek kare ----------
G={}
def kur(KD):
    G['var']=tara(KD);G['C']=cekimler()
    if not G['var']:raise SystemExit('hiç kare yok: '+KD)
    G['es']={k:(k if k in G['var'] else sorted(G['var'],key=lambda q:KAMERALAR.index(q))[KAMERALAR.index(k)%len(G['var'])]) for k in KAMERALAR}
def kare(f):
    import cv2,post
    cv2.setNumThreads(1)
    C=G['C'];c=next(x for x in C if x['f0']<=f<x['f1']);fx=c['fx'];n=c['f1']-c['f0'];u=(f-c['f0'])/max(1,n-1)
    src=kare_al(G['var'][G['es'][c['kam']]],kaynak(c,f));h,w=src.shape[:2]
    z=c['z0']+(c['z1']-c['z0'])*u;dx=dy=0.0;tv=son_vurus(f);td=(f-VK[DROP])/FPS
    if 'punch' in fx:
        z*=1+.06*math.exp(-tv/.085);g=7*math.exp(-tv/.11);dx+=gurultu(f,1)*g;dy+=gurultu(f,2)*g
    if 'drop' in fx and 0<=td<.6:
        z*=1+.10*math.exp(-td/.12);g=30*math.exp(-td/.16);dx+=gurultu(f*2.3,3)*g;dy+=gurultu(f*2.3,4)*g
    if 'koyu' in fx:dx+=gurultu(f*.11,5)*2;dy+=gurultu(f*.11,6)*2
    dx+=gurultu(f*.045,7)*5;dy+=gurultu(f*.04,9)*4;rot=math.radians(gurultu(f*.035,11)*.25);z*=1.015   # elde kamera: yalnız yavaş, yumuşak salınım (titreme yok)
    s=max(W/w,H/h)*z;z_eff=max(z,1.0)
    kx=c['opt'].get('kx',0)*(z_eff-1)/z_eff*w/2;ky=c['opt'].get('ky',0)*(z_eff-1)/z_eff*h/2      # kırpma merkezi (kaynak pikseli)
    cx=w/2+kx;cy=h/2+ky;ca,sa=s*math.cos(rot),s*math.sin(rot);M=np.float32([[ca,-sa,W/2-ca*cx+sa*cy+dx],[sa,ca,H/2-sa*cx-ca*cy+dy]])
    img=cv2.warpAffine(src,M,(W,H),flags=cv2.INTER_LANCZOS4 if s>1 else cv2.INTER_AREA,borderMode=cv2.BORDER_REFLECT_101)
    if 'son' in fx:                                                                                # kapanış: bulanıklaş
        ts=(f-c['f0'])/FPS;b=min(1,ts/.5)
        if b>0:img=cv2.addWeighted(img,1-b*.85,cv2.GaussianBlur(img,(0,0),2+b*14),b*.85,0)
    img=post.post(img,W,H,seed=f)
    if 'rgb' in fx:                                                                                # renk kayması
        k=int(round(9*math.exp(-tv/.09)+(16*math.exp(-td/.15) if 'drop' in fx and td>=0 else 0)))
        if k>0:img=np.dstack([np.roll(img[...,0],-k,1),img[...,1],np.roll(img[...,2],k,1)])
    o=img.astype(np.float32)
    if 'koyu' in fx:
        l=o.mean(2,keepdims=True);o=(l+(o-l)*.72)*.66*np.array([1.06,1.0,.93],np.float32)          # soğuk, koyu
        o*=min(1,.15+f/9)                                                                          # açılış kararmadan
    if 'kararma' in fx:o*=max(0,min(1,(c['f1']-1-f)/5))**1.3                                       # drop öncesi siyaha in
    if 'serit' in fx:
        b=int(H*.125*min(1,f/14));
        if b>0:o[:b]=0;o[-b:]=0
    fl=0.0
    if 'drop' in fx and td>=0:fl=max(fl,1.0*math.exp(-td/.075))
    if 'flas' in fx:fl=max(fl,.55*math.exp(-((f-c['f0'])/FPS)/.05))
    if fl>.01:o=o+(255-o)*fl
    if 'son' in fx:
        ts=(f-c['f0'])/FPS;o*=1-.72*min(1,ts/.55);o=np.clip(o,0,255).astype(np.uint8);L,Y=uc_kart()
        a=min(1,max(0,(ts-.28)/.3));o=bindir(o,L,a,1.12-.12*(1-(1-a)**3));o=bindir(o,Y,min(1,max(0,(ts-.7)/.3)))
        o=o.astype(np.float32)*min(1,max(0,(NF-f)/6))                                              # en sonda siyaha
    return np.clip(o,0,255).astype(np.uint8).tobytes()
# ---------- ana ----------
def main():
    a=sys.argv[1:];isci=3;bas=0;son=NF
    if '--isci' in a:i=a.index('--isci');isci=int(a[i+1]);del a[i:i+2]
    if '--bas' in a:i=a.index('--bas');bas=int(a[i+1]);del a[i:i+2]
    if '--son' in a:i=a.index('--son');son=int(a[i+1]);del a[i:i+2]
    pl='--plan' in a;a=[x for x in a if x!='--plan'];C=cekimler();satir,top=plan(C)
    print(f'süre {NF/FPS:.2f} sn, {NF} kare, drop kare {VK[DROP]} = {VK[DROP]/FPS:.3f} sn (şarkıda {T0+VK[DROP]/FPS:.2f})')
    print('GEREKEN KARELER (kamera: aralıklar = adet)')
    for k,bir,n,s in satir:print(f'  {k:6s}: '+', '.join(f'{x}-{y}' for x,y in bir)+f'  = {n} kare   (çekimler: '+' '.join(f'{x}-{y}' for x,y in s)+')')
    print(f'  TOPLAM {top} kare')
    for c in C:print(f"  {c['f0']/FPS:6.2f}-{c['f1']/FPS:6.2f} sn  {c['f1']-c['f0']:3d} kare  {c['kam']:6s} kaynak {kaynak(c,c['f0']):5.1f}-{kaynak(c,c['f1']-1):5.1f}  {' '.join(sorted(c['fx']))}")
    if pl or len(a)<2:return
    KD,OUT=a[0],a[1];os.makedirs(OUT,exist_ok=True);kur(KD)
    for k in KAMERALAR:
        if k in [c['kam'] for c in C]:
            if G['es'][k]!=k:print(f'UYARI: "{k}" kamerası yok, yerine "{G["es"][k]}" kullanılıyor')
    for k,bir,n,s in satir:
        d=G['var'][G['es'][k]];eks=[x for a_,b_ in bir for x in range(a_,b_+1) if x not in d]
        if eks:print(f'UYARI: {k} için {len(eks)} kare eksik ({eks[0]}..{eks[-1]}), en yakın kare kullanılacak')
    if not os.path.exists(LOGO) and not os.path.exists(LOGO2):
        subprocess.run(f'git -C /home/user/Bus-Tycoon-Game show claude/instagram-serisi:Tools/reels/assets/yazi.webp > "{LOGO2}"',shell=True,check=True)
    sessiz=os.path.join(OUT,'edit-sessiz.mp4');muzikli=os.path.join(OUT,'edit-muzikli.mp4')
    ff=subprocess.Popen(['ffmpeg','-y','-loglevel','error','-f','rawvideo','-pix_fmt','bgr24','-s',f'{W}x{H}','-r',str(FPS),'-i','-','-an',
        '-c:v','libx264','-preset','slow','-crf','17','-maxrate','24M','-bufsize','48M','-pix_fmt','yuv420p','-movflags','+faststart',sessiz],stdin=subprocess.PIPE)
    import multiprocessing as mp,time
    t=time.time()
    with mp.Pool(isci,initializer=kur,initargs=(KD,)) as p:
        for i,b in enumerate(p.imap(kare,range(bas,son),chunksize=4)):
            ff.stdin.write(b)
            if i%60==0:print(f'  kare {bas+i}/{son}  {time.time()-t:.0f} sn',flush=True)
    ff.stdin.close();ff.wait();sure=(son-bas)/FPS
    subprocess.run(['ffmpeg','-y','-loglevel','error','-i',sessiz,'-ss',f'{T0+bas/FPS:.3f}','-t',f'{sure:.3f}','-i',SARKI,'-map','0:v','-map','1:a',
        '-af',f'afade=t=in:st=0:d=0.15,afade=t=out:st={sure-.6:.3f}:d=0.6','-c:v','copy','-c:a','aac','-b:a','192k','-shortest','-movflags','+faststart',muzikli],check=True)
    print('bitti:',muzikli,sessiz,f'{time.time()-t:.0f} sn')
if __name__=='__main__':main()
