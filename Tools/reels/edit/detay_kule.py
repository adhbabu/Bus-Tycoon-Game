# Gökdelen detayları (gece): kat bantları, köşe kolonları, taç LED'leri, cephe aksan ışıkları, ikaz lambaları,
# podyum saçakları + alt aydınlatma, ışıklı kutu harf tabelalar (genel kelimeler, marka yok). sehir.py kancasından çağrılır.
import bpy,bmesh,math,random
from mathutils import Matrix
KELIME=['OTEL','KAFE','ECZANE','OTOPARK','MARKET','BANKA','PASTANE','RESTORAN','LOKANTA','BERBER','SPOR','PLAZA','AVM','KITAP','SANAT']
TEPE=['OTEL','PLAZA','BANKA','AVM','KULE','MERKEZ']
def ekle(G):
    obj=G['obj'];parts_mesh=G['parts_mesh'];pbr=G['pbr'];X0=G['X0'];VEL=G['VEL'];frames=G['frames'];KOYU=G['KOYU'];METAL=G['METAL'];BETON=G['BETON'];IKAZ=G['IKAZ']
    R=random.Random(77);xa=X0+VEL*min(frames)-150;xb=X0+VEL*max(frames)+300
    def isik(n,c,e):
        m=pbr(n,(.02,.02,.02),.4,0,e,c)
        try:m.cycles.emission_sampling='NONE'
        except Exception:pass
        return m
    LED=[isik('led_beyaz',(.8,.9,1),9),isik('led_camgobegi',(.1,.8,1),9),isik('led_kehribar',(1,.55,.15),9),isik('led_mor',(.75,.2,1),9),isik('led_kirmizi',(1,.08,.05),9),isik('led_yesil',(.15,1,.35),8)]
    TAB=[isik('tab_beyaz',(1,.95,.85),7),isik('tab_kirmizi',(1,.07,.04),8),isik('tab_mavi',(.12,.45,1),8),isik('tab_yesil',(.1,1,.3),7),isik('tab_sari',(1,.72,.1),7),isik('tab_pembe',(1,.15,.6),8)]
    SACAK=pbr('sacak_isik',(.02,.02,.02),.4,0,14,(1,.86,.66))          # saçak altı: gerçek ışık verir (örneklenir)
    KOVE=isik('kove',(1,.8,.5),5)
    bm=bmesh.new();bmesh.ops.create_icosphere(bm,subdivisions=1,radius=.28);IK=bpy.data.meshes.new('ikaz_k');bm.to_mesh(IK);bm.free();IK.materials.append(IKAZ)
    def yazi(txt,h,mat,par,loc,rz=0,kal=.03):
        cu=bpy.data.curves.new('tabela','FONT');cu.body=txt;cu.size=h;cu.align_x='CENTER';cu.extrude=.06;cu.offset=kal*h;cu.space_character=1.12;cu.materials.append(mat)
        o=obj('tabela',cu,par,loc);o.rotation_euler=(math.pi/2,0,rz);return o
    def halka(P,a,b,c,e,z0,z1,t,m):          # kutunun çevresinde t kadar dışarı taşan 4 şerit
        P+=[(a-t,b+t,c-t,c,z0,z1,z1,m),(a-t,b+t,e,e+t,z0,z1,z1,m),(a-t,a,c,e,z0,z1,z1,m),(b,b+t,c,e,z0,z1,z1,m)]
    n=0
    for K in G['KULELER']:
        cx=K['cx'];o=K['o'];sg=K['sg'];yf=K['yf'];w=K['w'];near=(yf==25);ikinci=(yf==78);gor=xa<cx<xb
        if not(xa-300<cx<xb+450):continue
        gm=K['gm'];fh=gm.get('fh',3.6);sp=gm.get('sp',.24);P=[];cam=[p for p in K['P'] if p[7]==0];renk=R.randrange(len(LED));tur=R.random()
        duz=[p for p in cam if abs(p[5]-p[6])<1e-6]
        # taç LED + korkuluk
        if duz and R.random()<.7:
            p=max(duz,key=lambda p:p[5]);a,b,c,e,z0,z1=p[0],p[1],p[2],p[3],p[4],p[5]
            halka(P,a,b,c,e,z1,z1+1.0,.06,0);halka(P,a,b,c,e,z1+.25,z1+.6,.16,2+renk)
            if R.random()<.4 and len(duz)>1:
                q=min(duz,key=lambda p:p[5]);halka(P,q[0],q[1],q[2],q[3],q[5]-.05,q[5]+.3,.14,2+renk)
        if not(near or ikinci or sg<0):
            if P:
                parts_mesh('kule_d',P,[KOYU,METAL]+LED,o,None)
            continue
        for p in cam:
            a,b,c,e,z0,z1=p[0],p[1],p[2],p[3],p[4],min(p[5],p[6])
            if gor and (near or ikinci) and tur<.42:          # kat bantları (gerçek geometri, shader ızgarasıyla hizalı)
                k=int(z0/fh)+1
                while k*fh+sp*fh<z1:
                    halka(P,a,b,c,e,k*fh+.03,k*fh+sp*fh*.55,.16 if near else .12,1 if renk%2 else 0);k+=1 if near else 2
            elif gor and (near or ikinci) and tur<.72:       # köşe kolonları
                for xx in(a,b):
                    for yy in(c,e):P.append((xx-.38,xx+.38,yy-.38,yy+.38,z0,z1+.6,z1+.6,0))
            if R.random()<.3:                                # cephe aksan ışığı: yola bakan köşelerde düşey LED
                yy=c if sg>0 else e
                for xx in(a,b):P.append((xx-.09,xx+.09,yy-.12*sg-.07,yy-.12*sg+.07,z0+.5,z1,z1,2+renk%3))
        if P:parts_mesh('kule_d',P,[KOYU,METAL]+LED,o,None)
        # çatı köşelerinde kırmızı ikaz
        if duz and (near or ikinci or sg<0):
            p=max(duz,key=lambda p:p[5])
            for xx in(p[0]+.5,p[1]-.5):
                for yy in(p[2]+.5,p[3]-.5):obj('ikaz',IK,o,(xx,yy,p[5]+1.25))
        # tepe tabelası
        if near and gor and duz and K['h']>55 and R.random()<.5:
            p=max(cam,key=lambda p:(p[1]-p[0])*(min(p[5],p[6])-p[4]));hh=min(5.2,(p[1]-p[0])*.16);txt=R.choice(TEPE)
            yazi(txt,hh,R.choice(TAB[:3]+TAB[4:5]),o,((p[0]+p[1])/2,p[2]-.12,min(p[5],p[6])-hh*1.9),0,.035)
        # podyum: saçak, alt ışık, kove, tabela bandı
        pod=[p for p in K['P'] if p[7]==1]
        if not(near and gor and pod):continue
        a,b,c,e,z0,ph=pod[0][:6];yfz=c if sg>0 else e;oy=-sg;Q=[];n+=1
        y0,y1=sorted((yfz,yfz+oy*.2));Q.append((a,b,y0,y1,4.55,5.8,5.8,0))                 # tabela bandı
        y0,y1=sorted((yfz+oy*.2,yfz+oy*.28));Q.append((a+.3,b-.3,y0,y1,4.5,4.56,4.56,2))   # bant altı ışık çizgisi
        y0,y1=sorted((yfz+oy*.05,yfz+oy*.45));Q.append((a,b,y0,y1,ph-.22,ph-.1,ph-.1,2))   # podyum saçağı altı kove
        gx=R.uniform(a+6,b-6);gw=R.uniform(3.2,4.6)                                        # giriş saçağı
        y0,y1=sorted((yfz,yfz+oy*3.1));Q.append((gx-gw,gx+gw,y0,y1,3.95,4.2,4.2,1))
        y0,y1=sorted((yfz+oy*.35,yfz+oy*2.85));Q.append((gx-gw+.3,gx+gw-.3,y0,y1,3.915,3.95,3.95,3))
        for xx in(gx-gw+.25,gx+gw-.25):
            y0,y1=sorted((yfz+oy*2.7,yfz+oy*2.95));Q.append((xx-.1,xx+.1,y0,y1,.15,3.95,3.95,1))   # saçak direkleri
        parts_mesh('podyum_d',Q,[KOYU,METAL,KOVE,SACAK],o,None)
        ns=max(2,int((b-a)/8.5));ks=R.sample(KELIME,min(ns,len(KELIME)))
        for i in range(ns):
            x=a+(b-a)*(i+.5)/ns
            if abs(x-gx)<gw*.6:continue
            yazi(ks[i%len(ks)],R.uniform(.78,.95),R.choice(TAB),o,(x,yfz+oy*.24,4.82),0 if sg>0 else math.pi)
    print('detay_kule: podyum',n,flush=True)
