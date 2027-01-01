# Sokak/zemin detayı (gece): ıslak asfalt, çizgiler, rögar, kedi gözü, gerçek sokak lambası ışıkları, dallı ağaçlar,
# yuvarlak gövdeli arabalar + far ışıkları, aynı yönde trafik, durak, trafik ışığı, yön tabelası, korkuluk, çiçeklik, bank, baba.
# sehir.py kancası çağırır: ekle(G)  (G = sehir.py globals()). Hepsi prosedürel; marka/yazı yok.
import bpy,bmesh,math,random
import numpy as np
from mathutils import Vector,Matrix

def ekle(G):
    obj=G['obj'];pbr=G['pbr'];MN=G['MN'];dunya=G['dunya'];X0=G['X0'];VEL=G['VEL'];frames=G['frames'];XA=G['XA'];XB=G['XB'];LAMBAE=G.get('LAMBAE',420);es_kapat=G['es_kapat']
    R=random.Random(77);fmax=max(frames);bx0=X0+VEL*min(frames);bx1=X0+VEL*fmax      # otobüsün dünya-yerel x aralığı
    fx0,fx1=bx0-190,bx1+380          # mobilya / yakın detay aralığı
    lx0,lx1=bx0-260,bx1+430          # gerçek ışık aralığı
    # ---------- yardımcılar ----------
    def tube(bm,p0,p1,r,mi=0,seg=8,r2=None):
        p0=Vector(p0);p1=Vector(p1);d=p1-p0
        q=bmesh.ops.create_cone(bm,cap_ends=True,segments=seg,radius1=r,radius2=r if r2 is None else r2,depth=d.length,matrix=Matrix.Translation((p0+p1)/2)@d.to_track_quat('Z','Y').to_matrix().to_4x4())
        for v in q['verts']:
            for f in v.link_faces:f.material_index=mi;f.smooth=True
    def box(bm,a,b,mi=0):
        a,b=[min(a[i],b[i]) for i in range(3)],[max(a[i],b[i]) for i in range(3)]
        q=bmesh.ops.create_cube(bm,size=1,matrix=Matrix.Translation([(a[i]+b[i])/2 for i in range(3)])@Matrix.Diagonal((b[0]-a[0],b[1]-a[1],b[2]-a[2],1)))
        for v in q['verts']:
            for f in v.link_faces:f.material_index=mi
    def mesh(name,build,mats):
        bm=bmesh.new();build(bm);me=bpy.data.meshes.new(name);bm.to_mesh(me);bm.free()
        for m in mats:me.materials.append(m)
        return me
    def yeniden(me,build):
        bm=bmesh.new();build(bm);bm.to_mesh(me);bm.free();me.update()
    def duz(name,faces,mat,z=.004):          # düz çokgenler: [(x,y),...]
        v=[];f=[]
        for pg in faces:
            b=len(v);v+=[(x,y,z) for x,y in pg];f.append(tuple(range(b,b+len(pg))))
        me=bpy.data.meshes.new(name);me.from_pydata(v,[],f);me.materials.append(mat);return obj(name,me,dunya)
    def dk(x0,x1,y0,y1):return [(x0,y0),(x1,y0),(x1,y1),(x0,y1)]
    def NZ(nt,scale,detail=2,rough=.5,vec=None,sx=1):
        n=nt.nodes.new('ShaderNodeTexNoise');n.inputs['Scale'].default_value=scale;n.inputs['Detail'].default_value=detail;n.inputs['Roughness'].default_value=rough
        co=nt.nodes.new('ShaderNodeTexCoord');src=vec or co.outputs['Object']
        if sx!=1:
            mp=nt.nodes.new('ShaderNodeMapping');mp.inputs['Scale'].default_value=(sx,1,1);nt.links.new(src,mp.inputs[0]);src=mp.outputs[0]
        nt.links.new(src,n.inputs['Vector']);return n.outputs[0]
    def SM(nt,v,a,b,c=0,d=1):
        m=nt.nodes.new('ShaderNodeMapRange');m.interpolation_type='SMOOTHSTEP';nt.links.new(v,m.inputs[0])
        for i,x in enumerate((a,b,c,d)):m.inputs[i+1].default_value=x
        return m.outputs[0]
    def BUMP(nt,h,strength,dist,nrm=None):
        b=nt.nodes.new('ShaderNodeBump');b.inputs['Distance'].default_value=dist;nt.links.new(h,b.inputs['Height'])
        if isinstance(strength,(int,float)):b.inputs['Strength'].default_value=strength
        else:nt.links.new(strength,b.inputs['Strength'])
        if nrm:nt.links.new(nrm,b.inputs['Normal'])
        return b.outputs[0]
    def XYZ(nt):
        co=nt.nodes.new('ShaderNodeTexCoord');sp=nt.nodes.new('ShaderNodeSeparateXYZ');nt.links.new(co.outputs['Object'],sp.inputs[0]);return co.outputs['Object'],sp.outputs
    def kopar(nt,P):
        for l in list(nt.links):
            if l.to_node==P:nt.links.remove(l)
    # ================= ISLAK ASFALT =================
    asf=bpy.data.materials['asfalt'];nt=asf.node_tree;P=nt.nodes['Principled BSDF'];kopar(nt,P);L=nt.links.new
    A=lambda a,b:MN(nt,'ADD',a,b);M=lambda a,b:MN(nt,'MULTIPLY',a,b);S=lambda a,b:MN(nt,'SUBTRACT',a,b);MA=lambda a,b,c:MN(nt,'MULTIPLY_ADD',a,b,c)
    oc,sp=XYZ(nt)
    Wp=4096;ya,yb=-9.75,16.45;yy=np.linspace(ya,yb,Wp);tr=np.zeros(Wp);jn=np.zeros(Wp);gt=np.zeros(Wp)
    for c in(-7.25,-3.5,.07,7.22,10.78,14.3):
        for s in(-.93,.93):tr+=np.exp(-((yy-c-s)/.25)**2)
    for c in(-5.43,-1.57,8.77,12.79):jn+=np.exp(-((yy-c)/.011)**2)
    for c in(-9.75,2.2,5.2,16.45):gt=np.maximum(gt,np.clip(1-np.abs(yy-c)/1.4,0,1)**2)
    px=np.stack([tr.clip(0,1),jn.clip(0,1),gt,np.ones(Wp)],1).astype(np.float32);px=np.concatenate([px,px],0)
    img=bpy.data.images.new('asf_profil',Wp,2,alpha=False,float_buffer=True);img.colorspace_settings.name='Non-Color';img.pixels.foreach_set(px.ravel())
    try:img.pack()
    except Exception as e:print('pack',e)
    ti=nt.nodes.new('ShaderNodeTexImage');ti.image=img;ti.extension='EXTEND';uv=nt.nodes.new('ShaderNodeCombineXYZ');L(MN(nt,'DIVIDE',S(sp[1],ya),yb-ya),uv.inputs[0]);uv.inputs[1].default_value=.5;L(uv.outputs[0],ti.inputs['Vector'])
    pc=nt.nodes.new('ShaderNodeSeparateColor');L(ti.outputs['Color'],pc.inputs[0]);TRK,JNT,GUT=pc.outputs[0],pc.outputs[1],pc.outputs[2]
    agg=NZ(nt,240,2,.6);ince=NZ(nt,38,3,.6);mid=NZ(nt,2.0,5,.55);big=NZ(nt,.2,4,.5,sx=.28)
    pud=SM(nt,A(A(big,M(TRK,.13)),A(M(GUT,.2),M(mid,.06))),.635,.69)                      # su birikintisi
    nc=nt.nodes.new('ShaderNodeTexNoise');nc.inputs['Scale'].default_value=1.7;nc.inputs['Detail'].default_value=3;L(oc,nc.inputs['Vector'])
    ad=nt.nodes.new('ShaderNodeVectorMath');ad.operation='MULTIPLY_ADD';L(nc.outputs['Color'],ad.inputs[0]);ad.inputs[1].default_value=(.45,.45,0);L(oc,ad.inputs[2])
    vo=nt.nodes.new('ShaderNodeTexVoronoi');vo.feature='DISTANCE_TO_EDGE';vo.inputs['Scale'].default_value=.62;L(ad.outputs[0],vo.inputs['Vector'])
    crk=M(SM(nt,vo.outputs['Distance'],.003,.011,1,0),SM(nt,NZ(nt,.45,3),.5,.58))          # çatlak ağı (yer yer)
    bk=nt.nodes.new('ShaderNodeTexBrick');bk.inputs['Scale'].default_value=.17;bk.inputs['Mortar Size'].default_value=0;bk.inputs['Color1'].default_value=(0,0,0,1);bk.inputs['Color2'].default_value=(1,1,1,1);bk.offset=.37;L(oc,bk.inputs['Vector'])
    pat=MN(nt,'GREATER_THAN',bk.outputs['Color'],.92)                                      # yama
    ciz=A(crk,JNT)
    v=M(MA(agg,.013,.004),MA(ince,.5,.75));v=M(v,MA(pat,-.42,1));v=M(v,MA(pud,-.45,1));v=M(v,MA(TRK,-.18,1));v=M(v,S(1,MN(nt,'MINIMUM',ciz,1)));L(v,P.inputs['Base Color'])
    L(MA(TRK,-.14,MA(pat,-.18,.62)),P.inputs['Roughness'])
    cw=MN(nt,'MINIMUM',A(MA(mid,.5,.5),A(pud,M(pat,.15))),1);cw=M(cw,MA(SM(nt,NZ(nt,3.5,3,.6,sx=.02),.4,.68),-.35,1));L(cw,P.inputs['Coat Weight'])
    ser=NZ(nt,5,3,.6,sx=.012);cr0=MA(TRK,-.008,MA(agg,.03,MA(SM(nt,ser,.35,.7),.055,.016)));L(MA(S(.006,cr0),pud,cr0),P.inputs['Coat Roughness'])
    try:P.inputs['Coat IOR'].default_value=1.33
    except Exception:pass
    P.inputs['Specular IOR Level'].default_value=.5
    h=A(A(agg,M(ince,.6)),A(M(ciz,-4),M(pat,-.8)));L(BUMP(nt,h,.8,.005),P.inputs['Normal'])
    L(BUMP(nt,A(M(agg,.06),M(mid,2.2)),M(S(1,pud),.16),.003),P.inputs['Coat Normal'])        # ISLAKLIK AYARI: cw (film miktarı), cr0 (film pürüzü), bu satırdaki .16 (dalga)
    # ================= ÇİZGİLER =================
    for o in [o for o in bpy.data.objects if o.name.startswith('cizgiler')]:bpy.data.objects.remove(o)
    cz=pbr('cizgi2',(.62,.62,.58),.42,coat=.5);nt=cz.node_tree;P=nt.nodes['Principled BSDF']
    nt.links.new(SM(nt,MN(nt,'ADD',NZ(nt,6,6,.62),MN(nt,'MULTIPLY',NZ(nt,80,2),.22)),.70,.78,1,0),P.inputs['Alpha'])
    nt.links.new(MN(nt,'MULTIPLY_ADD',NZ(nt,3,4),.4,.38),P.inputs['Base Color']);P.inputs['Coat Roughness'].default_value=.12
    GEC=[x for x in (66+240*k for k in range(-2,5)) if XA<x<XB]                            # yaya geçitleri
    def gecitte(x):return any(abs(x+2-xc)<7 for xc in GEC)
    fc=[]
    for y in(-9.25,1.9,5.5,16.0):fc.append(dk(XA-150,XB+350,y-.075,y+.075))
    x=XA-150
    while x<XB+350:
        if not gecitte(x):
            for y in(-1.75,-5.25,8.95,12.6):fc.append(dk(x,x+4,y-.065,y+.065))
        x+=12
    def ok(x,y,s):return [[(x,y-.09),(x+s*3.2,y-.09),(x+s*3.2,y+.09),(x,y+.09)][::s],[(x+s*3.2,y-.42),(x+s*5,y),(x+s*3.2,y+.42)][::s]]
    for xc in GEC:
        y=-9.05
        while y<1.6:fc.append(dk(xc-2,xc+2,y,y+.5));y+=1.0
        y=5.75
        while y<15.6:fc.append(dk(xc-2,xc+2,y,y+.5));y+=1.0
        fc.append(dk(xc-3.7,xc-3.3,-9.1,1.75));fc.append(dk(xc+3.3,xc+3.7,5.65,15.85))
    x=XA+30
    while x<XB:
        if not any(abs(x-xc)<30 for xc in GEC):
            for y in(-7.25,-3.5,.07):fc+=ok(x,y,1)
            for y in(7.22,10.78,14.3):fc+=ok(x+40,y,-1)
        x+=120
    for xc in GEC:
        for y in(-7.25,-3.5,.07):fc+=ok(xc-22,y,1)
        for y in(7.22,10.78,14.3):fc+=ok(xc+22,y,-1)
    duz('cizgiler2',fc,cz)
    kg=pbr('kedigozu',(.8,.8,.75),.25,0,2.2,(1,.88,.62));es_kapat(kg)
    def _kg(bm):
        x=XA-150+8
        while x<XB+350:
            if not gecitte(x-8):
                for y in(-1.75,-5.25,8.95,12.6):box(bm,(x-.05,y-.05,0),(x+.05,y+.05,.02))
            x+=12
    obj('kedigozu',mesh('kedigozu',_kg,[kg]),dunya)
    # ================= BORDÜR / KALDIRIM =================
    try:
        bd=G['bord'];nt=bd.node_tree;P=nt.nodes['Principled BSDF'];kopar(nt,P);oc,sp=XYZ(nt)
        dz=MN(nt,'LESS_THAN',MN(nt,'FRACT',sp[0]),.014);nt.links.new(MN(nt,'MULTIPLY',MN(nt,'MULTIPLY_ADD',dz,-.85,1),MN(nt,'MULTIPLY_ADD',NZ(nt,9,4),.3,.22)),P.inputs['Base Color'])
        nt.links.new(BUMP(nt,MN(nt,'ADD',MN(nt,'MULTIPLY',dz,-2),NZ(nt,70,3)),.5,.01),P.inputs['Normal']);P.inputs['Roughness'].default_value=.5;P.inputs['Coat Weight'].default_value=.45;P.inputs['Coat Roughness'].default_value=.1
        pk=G['par'];P=pk.node_tree.nodes['Principled BSDF'];nt=pk.node_tree;P.inputs['Coat Weight'].default_value=.4;P.inputs['Coat Roughness'].default_value=.09
        nt.links.new(MN(nt,'MULTIPLY_ADD',NZ(nt,1.3,4),.45,.28),P.inputs['Roughness'])
        for n in nt.nodes:
            if n.type=='TEX_BRICK':
                for k in('Color1','Color2'):n.inputs[k].default_value=tuple(c*.5 for c in n.inputs[k].default_value[:3])+(1,)
    except Exception as e:print('bordur',e)
    sari=pbr('hissedilir',(.5,.36,.04),.55,coat=.3);nt=sari.node_tree;P=nt.nodes['Principled BSDF'];oc,sp=XYZ(nt)
    nok=MN(nt,'MULTIPLY',MN(nt,'SINE',MN(nt,'MULTIPLY',sp[0],2*math.pi/.075)),MN(nt,'SINE',MN(nt,'MULTIPLY',sp[1],2*math.pi/.075)))
    nt.links.new(BUMP(nt,SM(nt,nok,.15,.5),.9,.012),P.inputs['Normal'])
    duz('hissedilir',[dk(XA-150,XB+350,-11.75,-11.35),dk(XA-150,XB+350,16.95,17.35)],sari,.153)
    # ================= RÖGAR / IZGARA =================
    rg=pbr('rogar',(.035,.033,.03),.42,1);nt=rg.node_tree;P=nt.nodes['Principled BSDF'];oc,sp=XYZ(nt)
    wv=nt.nodes.new('ShaderNodeTexWave');wv.wave_type='RINGS';wv.inputs['Scale'].default_value=11;nt.links.new(oc,wv.inputs['Vector'])
    ck=nt.nodes.new('ShaderNodeTexChecker');ck.inputs['Scale'].default_value=26;nt.links.new(oc,ck.inputs['Vector'])
    nt.links.new(BUMP(nt,MN(nt,'ADD',wv.outputs[0],MN(nt,'MULTIPLY',ck.outputs['Fac'],.6)),.9,.012),P.inputs['Normal'])
    ROG=mesh('rogar',lambda bm:bmesh.ops.create_circle(bm,cap_ends=True,segments=24,radius=.33),[rg])
    iz=pbr('izgara',(.03,.03,.03),.45,1);nt=iz.node_tree;P=nt.nodes['Principled BSDF'];oc,sp=XYZ(nt)
    yr=MN(nt,'GREATER_THAN',MN(nt,'SINE',MN(nt,'MULTIPLY',sp[0],2*math.pi/.055)),.1);nt.links.new(MN(nt,'MULTIPLY',yr,.04),P.inputs['Base Color']);nt.links.new(BUMP(nt,yr,1,.03),P.inputs['Normal'])
    IZG=mesh('izgara',lambda bm:box(bm,(-.3,-.19,0),(.3,.19,.006)),[iz])
    x=fx0
    while x<fx1:
        yl=R.choice((-7.25,-3.5,.07,7.22,10.78,14.3))+R.choice((-.93,0,0,.6,.93))
        if not gecitte(x):obj('rogar',ROG,dunya,(x,yl,.003)).rotation_euler=(0,0,R.uniform(0,6))
        x+=R.uniform(16,42)
    x=math.floor(fx0/30)*30+7
    while x<fx1:
        for y in(-9.5,1.95,5.45,16.2):obj('izgara',IZG,dunya,(x+R.uniform(-2,2),y,.001))
        x+=30
    # ================= SOKAK LAMBASI (armatür + gerçek ışık) =================
    lens=pbr('lamba_cam',(1,.8,.55),.3,0,LAMBAE*.13,(1,.74,.44));es_kapat(lens)
    def _lamba(bm):
        tube(bm,(0,0,0),(0,0,.6),.17,0,10,.125);tube(bm,(0,0,.6),(0,0,9.45),.105,0,10,.07)
        for s in(-1,1):
            pts=[(0,0,9.3),(0,s*.45,9.8),(0,s*1.35,10.1),(0,s*2.25,10.17)]
            for a,b in zip(pts,pts[1:]):tube(bm,a,b,.05,0,6)
            box(bm,(-.2,s*2.15,10.1),(.2,s*3.15,10.21));box(bm,(-.15,s*2.25,10.08),(.15,s*3.05,10.1),1)
    DIREK=G['DIREK'];yeniden(DIREK,_lamba);DIREK.materials[1]=lens
    sp1=bpy.data.lights.new('sokak','SPOT');sp1.energy=LAMBAE*3.4;sp1.color=(1,.72,.42);sp1.spot_size=math.radians(150);sp1.spot_blend=.65;sp1.shadow_soft_size=.14
    sp2=sp1.copy();sp2.energy=sp1.energy*.5
    for o in [o for o in dunya.children if o.name.startswith('direk') and lx0<o.location.x<lx1]:
        for s in(-1,1):obj('sokak',sp1 if o.scale.z>.95 else sp2,dunya,(o.location.x,o.location.y+s*2.65*o.scale.y,o.location.z+10.04*o.scale.z))
    # ================= AĞAÇLAR (dal + yaprak kümeleri) =================
    def _agac(seed):
        def b(bm):
            r=random.Random(seed*13+5);tube(bm,(0,0,0),(0,0,2.5),.17,1,8,.11);tube(bm,(0,0,2.5),(.1,0,4.5),.11,1,6,.03);tips=[(0,0,3.7),(.1,0,4.7)]
            for i in range(6):
                a=i*1.05+r.uniform(-.3,.3);l=r.uniform(1.0,1.7);z1=r.uniform(3.0,4.5);p1=(math.cos(a)*l,math.sin(a)*l,z1)
                tube(bm,(0,0,r.uniform(1.9,2.5)),p1,.07,1,5,.03);tips.append(p1);tips.append((p1[0]*.45+r.uniform(-.3,.3),p1[1]*.45+r.uniform(-.3,.3),z1+r.uniform(.6,1.1)))
            for t in tips:
                rr=r.uniform(.6,.95)
                for k in range(105):
                    d=Vector((r.gauss(0,1),r.gauss(0,1),r.gauss(0,1))).normalized()*rr*r.uniform(.2,1)**.5;c=Vector(t)+Vector((d.x,d.y,d.z*.75));s=r.uniform(.13,.24)
                    n=Vector((r.gauss(0,1),r.gauss(0,1),r.gauss(0,1)+.6)).normalized();u=n.orthogonal().normalized();w=n.cross(u)
                    bm.faces.new([bm.verts.new(c+u*s*a1+w*s*b1) for a1,b1 in((-1,-.62),(1,-.62),(1,.62),(-1,.62))]).material_index=0
        return b
    for i,me in enumerate(G['AGAC']):yeniden(me,_agac(i))
    up=bpy.data.lights.new('agacalt','SPOT');up.energy=170;up.color=(1,.86,.6);up.spot_size=math.radians(95);up.spot_blend=.8;up.shadow_soft_size=.08
    for o in [o for o in dunya.children if o.name.startswith('agac') and lx0<o.location.x<lx1 and abs(o.location.y-3.7)<.1]:
        q=obj('agacalt',up,dunya,(o.location.x+.8,3.7,.5));q.rotation_euler=(math.pi,.35,0)
    # ================= ARABALAR =================
    def halka(x,zb,zt,wb,wt=None,n=14,e=3.4):
        wt=wb if wt is None else wt;out=[]
        for k in range(n):
            a=2*math.pi*k/n;c=math.cos(a);s=math.sin(a);y=math.copysign(abs(c)**(2/e),c);z=math.copysign(abs(s)**(2/e),s);t=(z+1)/2;out.append((x,y*(wb+(wt-wb)*t),zb+(zt-zb)*t))
        return out
    def loft(bm,rings,mi):
        vr=[[bm.verts.new(p) for p in r] for r in rings];fs=[];n=len(vr[0])
        for a,b in zip(vr,vr[1:]):
            for k in range(n):fs.append(bm.faces.new((a[k],a[(k+1)%n],b[(k+1)%n],b[k])))
        fs.append(bm.faces.new(vr[0]));fs.append(bm.faces.new(vr[-1][::-1]))
        for f in fs:f.material_index=mi;f.smooth=True
        return fs
    GOV=[(-2.28,.42,.66,.6),(-2.2,.32,.74,.8),(-1.9,.27,.8,.88),(-1.0,.26,.9,.92),(0,.26,.93,.93),(1.2,.26,.95,.92),(1.95,.28,.93,.88),(2.2,.34,.88,.8),(2.28,.45,.8,.6)]
    KAB=[(-1.2,.86,.9,.8,.78),(-.5,.86,1.39,.84,.66),(.1,.86,1.45,.84,.68),(.95,.86,1.42,.84,.66),(1.8,.86,.93,.8,.76)]
    def _araba(bm):
        loft(bm,[halka(*s) for s in GOV],0);fs=loft(bm,[halka(*s) for s in KAB],1);bmesh.ops.recalc_face_normals(bm,faces=bm.faces[:])
        for f in fs:
            if f.normal.z>.8:f.material_index=0
        for x in(-1.4,1.38):
            for s in(-1,1):tube(bm,(x,s*.66,.33),(x,s*.94,.33),.33,2,14);tube(bm,(x,s*.94,.33),(x,s*.955,.33),.2,5,10)
        for s in(-1,1):
            box(bm,(-2.285,s*.42,.55),(-2.1,s*.74,.68),3);box(bm,(2.1,s*.38,.66),(2.285,s*.75,.77),4)
        box(bm,(2.2,-.4,.7),(2.29,.4,.735),4)
    ARABA=G['ARABA'];yeniden(ARABA,_araba);ARABA.materials.append(G['METAL'])
    for nm,e in(('FARM',160),('STOPM',55)):
        try:G[nm].node_tree.nodes['Principled BSDF'].inputs['Emission Strength'].default_value=e
        except Exception as ex:print(nm,ex)
    far=bpy.data.lights.new('arabafar','SPOT');far.energy=1500;far.color=(1,.94,.84);far.spot_size=1.35;far.spot_blend=.6;far.shadow_soft_size=.1
    fq=Vector((-1,0,-.11)).to_track_quat('-Z','Y').to_euler()
    def farla(o):
        q=obj('arabafar',far,o,(-2.4,0,.62));q.rotation_euler=fq
    for o in [o for o in G['arabalar']]:
        vc=min(((7.1,.78),(10.75,.86),(14.35,.7)),key=lambda t:abs(t[0]-o.location.y))[1];x0=o.location.x+vc*100
        if bx0-230<x0<bx1+fmax*.86+340:farla(o)
    # aynı yönde giden trafik (önde stoplar, arkada farlar); kameraların önüne girmesin diye otobüsten uzak
    for rel,y,dv in((34,-3.5,.03),(58,-7.25,-.02),(92,-3.5,.05),(128,.07,.02),(170,-7.25,.04),(235,-3.5,0),(-46,-7.25,-.03),(-84,-3.5,.02),(-130,.07,-.02),(-190,-7.25,0)):
        o=obj('dunya_araba',ARABA,dunya,(0,y,0));o.rotation_euler=(0,0,math.pi);o.material_slots[0].link='OBJECT';o.material_slots[0].material=R.choice(G['BOYA']);o.scale=(R.uniform(.94,1.06),1,R.uniform(.95,1.18))
        for f in(0,100):o.location.x=bx0+rel+(VEL+dv)*(f-min(frames));o.keyframe_insert('location',frame=f)
        G['arabalar'].append(o);farla(o)
    # ================= SOKAK MOBİLYASI =================
    KOYU=G['KOYU'];METAL=G['METAL'];BETON=G['BETON'];ACAM=G['ACAM']
    ahsap=pbr('ahsap',(.16,.09,.045),.5,coat=.3);beyaz=pbr('reflektor',(.8,.8,.8),.4,0,.6);led=pbr('led',(1,1,1),.3,0,14,(.82,.92,1));es_kapat(led,beyaz)
    pano=pbr('durakpano',(1,1,1),.3,0,5);nt=pano.node_tree;P=nt.nodes['Principled BSDF'];oc,sp=XYZ(nt)
    rp=nt.nodes.new('ShaderNodeValToRGB');rp.color_ramp.elements[0].color=(.04,.5,.55,1);rp.color_ramp.elements[1].color=(1,.75,.4,1);nt.links.new(MN(nt,'ADD',MN(nt,'MULTIPLY',sp[2],.5),MN(nt,'MULTIPLY',NZ(nt,1.3,2),.5)),rp.inputs[0]);nt.links.new(rp.outputs[0],P.inputs['Emission Color']);es_kapat(pano)
    BABA=mesh('baba',lambda bm:(tube(bm,(0,0,0),(0,0,.85),.075,0,8),tube(bm,(0,0,.62),(0,0,.72),.08,1,8),tube(bm,(0,0,.85),(0,0,.9),.075,0,8,.03)),[KOYU,beyaz])
    def _bank(bm):
        for i in range(4):box(bm,(-.9,-.22+i*.12,.44),(.9,-.13+i*.12,.48),0)
        for i in range(3):box(bm,(-.9,.27,.58+i*.13),(.9,.3,.68+i*.13),0)
        for x in(-.75,.75):box(bm,(x-.03,-.2,0),(x+.03,.3,.44),1);box(bm,(x-.03,.24,.44),(x+.03,.31,.95),1)
    BANK=mesh('bank',_bank,[ahsap,KOYU])
    COP=mesh('cop',lambda bm:(tube(bm,(0,0,.08),(0,0,.82),.2,0,12,.23),tube(bm,(0,0,.82),(0,0,.88),.245,1,12),tube(bm,(0,0,0),(0,0,.08),.05,1,6)),[KOYU,METAL])
    def _durak(bm):
        for x in(-1.95,1.95):
            for y in(-.6,.6):tube(bm,(x,y,0),(x,y,2.42),.04,0,6)
        box(bm,(-2.25,-.85,2.42),(2.25,.8,2.5),0);box(bm,(-1.85,-.1,2.395),(1.85,.02,2.42),2);box(bm,(-1.93,.58,.35),(1.93,.61,2.25),1)
        box(bm,(-1.3,.1,.43),(1.3,.5,.48),3);box(bm,(-1.2,.25,0),(-1.14,.35,.43),0);box(bm,(1.14,.25,0),(1.2,.35,.43),0)
        box(bm,(1.93,-.58,.35),(2.03,.58,2.25),0);box(bm,(1.925,-.5,.45),(2.035,.5,2.15),4)
    DURAK=mesh('durak',_durak,[KOYU,ACAM,led,ahsap,pano])
    dl=bpy.data.lights.new('durak','AREA');dl.shape='RECTANGLE';dl.size=3.4;dl.size_y=.5;dl.energy=160;dl.color=(.82,.92,1)
    kir=pbr('sinyal_k',(.12,.01,.01),.3);sar=pbr('sinyal_s',(.14,.08,.01),.3);yes=pbr('sinyal_y',(.1,1,.45),.3,0,30);es_kapat(yes)
    def _sinyal(bm):
        tube(bm,(0,0,0),(0,0,.5),.16,0,8,.12);tube(bm,(0,0,.5),(0,0,6.7),.11,0,8,.08);tube(bm,(0,0,6.35),(0,7.9,6.6),.07,0,6,.05)
        for y in(2.9,6.65):
            box(bm,(-.17,y-.19,5.5),(.17,y+.19,6.5),0);box(bm,(-.3,y-.26,5.44),(-.17,y+.26,6.56),0)
            for z,mi in((6.25,1),(5.98,2),(5.71,3)):tube(bm,(-.315,y,z),(-.3,y,z),.105,mi,12)
        box(bm,(-.14,-.16,2.5),(.14,.16,3.4),0)
        for z,mi in((3.18,1),(2.95,2),(2.72,3)):tube(bm,(-.155,0,z),(-.14,0,z),.085,mi,10)
    SINYAL=mesh('sinyal',_sinyal,[KOYU,kir,sar,yes])
    tab=pbr('tabela',(.01,.05,.3),.45,0,.35,(.01,.06,.4));tby=pbr('tabela_b',(.85,.85,.85),.45,0,.9);es_kapat(tab,tby)
    def _tabela(bm):
        for y in(0,12.95):tube(bm,(0,y,0),(0,y,8.1),.16,0,8,.12)
        for z in(7.0,7.9):tube(bm,(0,0,z),(0,12.95,z),.07,0,6)
        for i in range(8):tube(bm,(0,i*1.62,7.0 if i%2 else 7.9),(0,(i+1)*1.62,7.9 if i%2 else 7.0),.04,0,5)
        rr=random.Random(3)
        for y0,y1 in((.8,5.6),(6.5,12.3)):
            box(bm,(-.2,y0,6.15),(-.12,y1,8.65),1)
            for a,b,c,d in((y0+.08,y1-.08,6.23,6.29),(y0+.08,y1-.08,8.51,8.57),(y0+.08,y0+.14,6.23,8.57),(y1-.14,y1-.08,6.23,8.57)):box(bm,(-.215,a,c),(-.2,b,d),2)
            for k in range(2):
                yc=y0+(y1-y0)*(.28+.44*k);box(bm,(-.215,yc-.07,6.55),(-.2,yc+.07,7.25),2)
                v=[bm.verts.new((-.21,yc+a,z)) for a,z in((-.3,6.75),(0,6.42),(.3,6.75))];bm.faces.new(v).material_index=2
                for j in range(2):
                    ww=rr.uniform(.5,.95);box(bm,(-.215,yc-ww,8.2-j*.42),(-.2,yc+ww,8.38-j*.42),2)
    TABELA=mesh('tabela',_tabela,[KOYU,tab,tby])
    yap=G['YAP'];cic=pbr('cicek',(.75,.12,.3),.5);toprak=pbr('saksitoprak',(.03,.022,.015),.9)
    def _ciceklik(bm):
        box(bm,(-.85,-.42,0),(.85,.42,.5),0);box(bm,(-.78,-.35,.5),(.78,.35,.52),1);r=random.Random(9)
        for k in range(260):
            c=Vector((r.uniform(-.75,.75),r.uniform(-.33,.33),.52+abs(r.gauss(0,.22))));s=r.uniform(.06,.13);n=Vector((r.gauss(0,1),r.gauss(0,1),r.gauss(0,1)+.5)).normalized();u=n.orthogonal().normalized();w=n.cross(u)
            bm.faces.new([bm.verts.new(c+u*s*a1+w*s*b1) for a1,b1 in((-1,-.7),(1,-.7),(1,.7),(-1,.7))]).material_index=3 if k%6==0 else 2
    CICEK=mesh('ciceklik',_ciceklik,[BETON,toprak,yap,cic])
    # yerleştirme
    x=math.floor(fx0/2.5)*2.5
    while x<fx1:
        if not any(abs(x-xc)<3.2 for xc in GEC):obj('baba',BABA,dunya,(x,16.82,.15))
        x+=2.5
    x=math.floor(fx0/30)*30
    while x<fx1:
        k=round((x-XA)/30)
        for dx in(4.6,25.4):
            if not any(abs(x+dx-xc)<4 for xc in GEC):obj('ciceklik',CICEK,dunya,(x+dx,3.7,.17)).scale=(1,1,R.uniform(.9,1.1))
        obj('bank',BANK,dunya,(x+8+R.uniform(-1,1),19.0,.15));obj('cop',COP,dunya,(x+10.3,19.1,.15))
        if k%2==0:
            q=obj('bank',BANK,dunya,(x+22,-10.9,.15));q.rotation_euler=(0,0,math.pi);obj('cop',COP,dunya,(x+24,-10.8,.15))
        if k%4==1:
            obj('durak',DURAK,dunya,(x+0,18.45,.15))
            if lx0<x<lx1:obj('durakisik',dl,dunya,(x,18.4,2.5))
        x+=30
    for xc in GEC:
        if not fx0-200<xc<fx1+200:continue
        obj('sinyal',SINYAL,dunya,(xc-3.9,-10.15,.15));q=obj('sinyal',SINYAL,dunya,(xc+3.9,16.85,.15));q.rotation_euler=(0,0,math.pi)
        G['parts_mesh']('gecit_refuj',[(xc-2.2,xc+2.2,2.2,5.2,0,.24,.24,0)],[G['par']],dunya,None)
    for xt in (186+240*k for k in range(-2,5)):
        if fx0-200<xt<fx1+300:obj('tabela',TABELA,dunya,(xt,-10.2,.15))
    # refüj korkuluğu (tek mesh)
    def _kork(bm):
        a=math.floor((fx0-40)/2.5)*2.5;b=fx1+120;seg=[];s0=a;x=a
        while x<=b:
            gec=any(abs(x-xc)<2.6 for xc in GEC)
            if not gec:
                for y in(2.6,4.8):tube(bm,(x,y,.18),(x,y,.82),.025,0,5)
            if gec and s0 is not None and x-2.5>s0:seg.append((s0,x-2.5));s0=None
            if not gec and s0 is None:s0=x
            x+=2.5
        if s0 is not None:seg.append((s0,b))
        for p,q in seg:
            for y in(2.6,4.8):
                for z in(.5,.8):tube(bm,(p,y,z),(q,y,z),.022,0,5)
    obj('korkuluk',mesh('korkuluk',_kork,[METAL]),dunya)
    print('detay_sokak: tamam',len(bpy.data.objects),'nesne')
