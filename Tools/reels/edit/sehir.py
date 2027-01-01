# Gün batımında cam gökdelenli bulvar (Ankara havası) + 3B otobüs.
# Kullanım: python sehir.py KAMERA KARELER W H SPP KLASOR X0     (KARELER: "0-74" ya da "5,20")
#          blender -b -P sehir.py -- KAMERA KARELER W H SPP KLASOR X0   (ekran kartı varsa ekran.py onu açar)
# Teknikler: displacement (refüj toprağı), 3B model, instancing (ağaç/direk/klima/lamel/araba), normal map (cam paneller, asfalt, parke),
# PBR, ışın izlemeli gölge, AO (fast GI), HDR gökyüzü, atmosfer (uzaklık sisi), parçacık (teker tozu). Bloom + renk: post.py
import bpy,bmesh,math,random,sys,os
from mathutils import Vector,Euler,Matrix
A=sys.argv[sys.argv.index('--')+1:] if '--' in sys.argv else sys.argv[1:];CAM=A[0];FR=A[1];W,H,SPP=int(A[2]),int(A[3]),int(A[4]);OUT=A[5];X0=float(A[6]) if len(A)>6 else 200.0
D=os.path.dirname(os.path.abspath(__file__))+os.sep;sys.path.insert(0,D);OUT=os.path.abspath(OUT);os.makedirs(OUT,exist_ok=True)
frames=list(range(int(FR.split('-')[0]),int(FR.split('-')[1])+1)) if '-' in FR else [int(x) for x in FR.split(',')]
if '-' in FR and int(FR.split('-')[0])>int(FR.split('-')[1]):frames=list(range(int(FR.split('-')[0]),int(FR.split('-')[1])-1,-1))      # 53-0: sondan başa (ikinci işçi)
VEL=.8;XA,XB=-300.,1000.;AZ=math.radians(-32);EL=math.radians(9)
SKY=.09;SUNE=.1;POZ=1.6;DOLGU=.05;LITK=1.7;LITS=.4;LAMBAE=420          # gök gücü, güneş gücü, pozlama, kamera dolgu ışığı
R=random.Random(11)
bpy.ops.wm.read_factory_settings(use_empty=True);sc=bpy.context.scene;col=sc.collection
import bus3d
root,wheels,info=bus3d.build_bus(D,N=75,rad=75*VEL/0.525,FMAX=420)
_ug=bpy.data.lights.new('altisik','AREA');_ug.shape='RECTANGLE';_ug.size=9.6;_ug.size_y=2.0;_ug.energy=260;_ug.color=(.1,.22,1);_uo=bpy.data.objects.new('altisik',_ug);bpy.context.scene.collection.objects.link(_uo);_uo.parent=bpy.data.objects['govde_kok'];_uo.location=(-.3,0,.2);_uo.visible_glossy=False
# hız: otobüsün değiştiricilerini (boolean davlumbaz, pah) bir kez uygula; yoksa her karede yeniden hesaplanır
_dg=bpy.context.evaluated_depsgraph_get()
for _o in [o for o in bpy.data.objects if o.type=='MESH' and o.modifiers]:
    _me=bpy.data.meshes.new_from_object(_o.evaluated_get(_dg));_o.modifiers.clear();_o.data=_me
def obj(name,me,par=None,loc=None):
    o=bpy.data.objects.new(name,me);col.objects.link(o);o.parent=par
    if loc:o.location=loc
    return o
for _o in bpy.data.objects:            # otobüs farlarının yoldaki ışık havuzu gün batımında patlamasın
    if _o.type=='LIGHT' and _o.data.type=='SPOT':_o.data.energy*=.22
dunya=obj('dunya',None)          # kayan dünya (otobüs yerinde durur)
MATS=[]
def pbr(n,c,r=.5,m=0,e=0,ec=None,coat=0):
    x=bpy.data.materials.new(n);x.use_nodes=True;p=x.node_tree.nodes['Principled BSDF'];p.inputs['Base Color'].default_value=(*c,1);p.inputs['Roughness'].default_value=r;p.inputs['Metallic'].default_value=m;p.inputs['Coat Weight'].default_value=coat
    if e:p.inputs['Emission Color'].default_value=(*(ec or c),1);p.inputs['Emission Strength'].default_value=e
    MATS.append(x);return x
def MN(nt,op,a,b=None,c=None):
    n=nt.nodes.new('ShaderNodeMath');n.operation=op
    for i,v in enumerate((a,b,c)):
        if v is None:continue
        if isinstance(v,(int,float)):n.inputs[i].default_value=v
        else:nt.links.new(v,n.inputs[i])
    return n.outputs[0]
def MIX(nt,f,a,b):
    n=nt.nodes.new('ShaderNodeMixRGB')
    for i,v in enumerate((f,a,b)):
        if isinstance(v,(int,float)):n.inputs[i].default_value=v
        elif isinstance(v,tuple):n.inputs[i].default_value=(*v,1)
        else:nt.links.new(v,n.inputs[i])
    return n.outputs[0]
def addbump(m,scale,strength,detail=6,dist=.02):
    nt=m.node_tree;p=nt.nodes['Principled BSDF'];co=nt.nodes.new('ShaderNodeTexCoord');nz=nt.nodes.new('ShaderNodeTexNoise');nz.inputs['Scale'].default_value=scale;nz.inputs['Detail'].default_value=detail;bp=nt.nodes.new('ShaderNodeBump');bp.inputs['Strength'].default_value=strength;bp.inputs['Distance'].default_value=dist
    nt.links.new(co.outputs['Object'],nz.inputs['Vector']);nt.links.new(nz.outputs[0],bp.inputs['Height']);nt.links.new(bp.outputs[0],p.inputs['Normal']);return nz
def parts_mesh(name,parts,mats,par,loc):
    v=[];f=[];mi=[]
    for x0,x1,y0,y1,z0,za,zb,m in parts:
        b=len(v);v+=[(x0,y0,z0),(x1,y0,z0),(x1,y1,z0),(x0,y1,z0),(x0,y0,za),(x1,y0,zb),(x1,y1,zb),(x0,y1,za)]
        f+=[tuple(b+i for i in q) for q in((0,3,2,1),(4,5,6,7),(0,1,5,4),(1,2,6,5),(2,3,7,6),(3,0,4,7))];mi+=[m]*6
    me=bpy.data.meshes.new(name);me.from_pydata(v,[],f)
    for m in mats:me.materials.append(m)
    me.polygons.foreach_set('material_index',mi);return obj(name,me,par,loc)
def strip(name,y0,y1,z0,z1,m,x0=XA-150,x1=XB+350):return parts_mesh(name,[(x0,x1,y0,y1,z0,z1,z1,0)],[m],dunya,None)
# ================= YOL =================
asf=pbr('asfalt',(.018,.018,.02),.5);addbump(asf,150,.3,8,.01)
nt=asf.node_tree;pp=nt.nodes['Principled BSDF'];co=nt.nodes.new('ShaderNodeTexCoord');n2=nt.nodes.new('ShaderNodeTexNoise');n2.inputs['Scale'].default_value=.3;n2.inputs['Detail'].default_value=5;mr=nt.nodes.new('ShaderNodeMapRange');mr.inputs[1].default_value=.4;mr.inputs[2].default_value=.64;mr.inputs[3].default_value=.05;mr.inputs[4].default_value=.36;pp.inputs['Coat Weight'].default_value=1.0;pp.inputs['Coat Roughness'].default_value=.035;pp.inputs['Specular IOR Level'].default_value=.6
nt.links.new(co.outputs['Object'],n2.inputs['Vector']);nt.links.new(n2.outputs[0],mr.inputs[0]);nt.links.new(mr.outputs[0],pp.inputs['Roughness'])      # ıslak yamalar
strip('asfalt',-9.75,16.45,-.05,0,asf)
zem=pbr('zemin',(.07,.07,.065),.85);addbump(zem,3,.6,6);strip('zemin',-900,900,-.2,-.03,zem,XA-700,XB+900)
cim=pbr('cim',(.035,.075,.018),.9);addbump(cim,22,1.2,8);strip('cim',-29.5,-13.5,0,.06,cim)
CIZ=pbr('cizgi',(.55,.55,.52),.5);lp=[]
for y in(-9.25,1.9,5.5,16.0):lp.append((XA-150,XB+350,y-.08,y+.08,.001,.007,.007,0))
x=XA-150
while x<XB+350:
    for y in(-1.75,-5.25,8.95,12.6):lp.append((x,x+4,y-.07,y+.07,.001,.007,.007,0))
    x+=12
parts_mesh('cizgiler',lp,[CIZ],dunya,None)
bord=pbr('bordur',(.42,.41,.39),.45);addbump(bord,60,.25,4,.01)
for y0,y1,z in((-9.75,-9.5,.16),(2.2,2.47,.2),(4.93,5.2,.2),(16.2,16.45,.16)):strip('bordur',y0,y1,0,z,bord)
# parke kaldırım (brick + bump)
par=pbr('parke',(.3,.28,.26),.7);nt=par.node_tree;pp=nt.nodes['Principled BSDF'];co=nt.nodes.new('ShaderNodeTexCoord');bk=nt.nodes.new('ShaderNodeTexBrick');bk.inputs['Scale'].default_value=2.2;bk.inputs['Mortar Size'].default_value=.012;bk.inputs['Color1'].default_value=(.33,.3,.27,1);bk.inputs['Color2'].default_value=(.24,.22,.21,1);bk.inputs['Mortar'].default_value=(.06,.06,.06,1)
nt.links.new(co.outputs['Object'],bk.inputs['Vector']);nt.links.new(bk.outputs['Color'],pp.inputs['Base Color']);bp=nt.nodes.new('ShaderNodeBump');bp.inputs['Strength'].default_value=.8;bp.inputs['Distance'].default_value=.012;bp.invert=True;nt.links.new(bk.outputs['Fac'],bp.inputs['Height']);nt.links.new(bp.outputs[0],pp.inputs['Normal'])
strip('kaldirim',-13.5,-9.75,0,.15,par);strip('kaldirim',16.45,21.5,0,.15,par)
# refüj: GERÇEK displacement'li toprak/çim (yoğun grid)
top=pbr('toprak',(.05,.07,.025),.95);nt=top.node_tree;pp=nt.nodes['Principled BSDF'];co=nt.nodes.new('ShaderNodeTexCoord');nz=nt.nodes.new('ShaderNodeTexNoise');nz.inputs['Scale'].default_value=1.6;nz.inputs['Detail'].default_value=9;nz.inputs['Roughness'].default_value=.62
nt.links.new(co.outputs['Object'],nz.inputs['Vector']);cr=nt.nodes.new('ShaderNodeValToRGB');cr.color_ramp.elements[0].position=.38;cr.color_ramp.elements[0].color=(.075,.05,.03,1);cr.color_ramp.elements[1].position=.6;cr.color_ramp.elements[1].color=(.03,.085,.015,1);nt.links.new(nz.outputs[0],cr.inputs[0]);nt.links.new(cr.outputs[0],pp.inputs['Base Color'])
dp=nt.nodes.new('ShaderNodeDisplacement');dp.inputs['Scale'].default_value=.3;dp.inputs['Midlevel'].default_value=.42;nt.links.new(nz.outputs[0],dp.inputs['Height']);nt.links.new(dp.outputs[0],next(n for n in nt.nodes if n.type=='OUTPUT_MATERIAL').inputs['Displacement'])
try:top.displacement_method='BOTH'
except Exception:top.cycles.displacement_method='BOTH'
def grid(name,x0,x1,nx,y0,y1,ny,z,m):
    v=[(x0+(x1-x0)*i/nx,y0+(y1-y0)*j/ny,z) for i in range(nx+1) for j in range(ny+1)];f=[(i*(ny+1)+j,(i+1)*(ny+1)+j,(i+1)*(ny+1)+j+1,i*(ny+1)+j+1) for i in range(nx) for j in range(ny)]
    me=bpy.data.meshes.new(name);me.from_pydata(v,[],f);me.materials.append(m)
    for p in me.polygons:p.use_smooth=True
    return obj(name,me,dunya)
gx0=max(XA,X0-90);gx1=min(XB,X0+VEL*max(frames)+190)          # yalnız görünen bölüm yoğun
grid('refuj',gx0,gx1,int((gx1-gx0)/.14),2.47,4.93,22,.15,top);strip('refuj_uzak',2.47,4.93,0,.17,cim)
# ================= PROSEDÜREL CAM CEPHE =================
def cephe(name,tint,fw,fh,litp,lits,mw=.07,sp=.24,frame=(.27,.26,.25),rough=.045,rw=3,dep=5.5,raf=0):
    # cam giydirme cephe: panel ızgarası + kabartı (bump) + İÇ MEKÂN EŞLEME (parallax oda: tavan/duvar/zemin, armatür, mobilya, stor)
    litp=min(.9,litp*LITK);lits=lits*LITS
    m=bpy.data.materials.new(name);m.use_nodes=True;nt=m.node_tree;P=nt.nodes['Principled BSDF'];N=nt.nodes.new;L=nt.links.new;MATS.append(m);m['fw']=fw;m['fh']=fh;m['sp']=sp
    M=lambda op,a,b=None,c=None:MN(nt,op,a,b,c)
    tc=N('ShaderNodeTexCoord');so=N('ShaderNodeSeparateXYZ');L(tc.outputs['Object'],so.inputs[0]);sn=N('ShaderNodeSeparateXYZ');L(tc.outputs['Normal'],sn.inputs[0]);oi=N('ShaderNodeObjectInfo')
    ax=M('ABSOLUTE',sn.outputs[0]);ay=M('ABSOLUTE',sn.outputs[1]);nz=M('GREATER_THAN',sn.outputs[2],.5)
    u=M('ADD',M('MULTIPLY',so.outputs[0],ay),M('MULTIPLY',so.outputs[1],ax));U=M('DIVIDE',u,fw);V=M('DIVIDE',so.outputs[2],fh)
    fu=M('FRACT',U);fv=M('FRACT',V);iu=M('FLOOR',U);iv=M('FLOOR',V)
    mul=M('MAXIMUM',M('LESS_THAN',fu,mw),M('LESS_THAN',fv,sp));cam=M('MULTIPLY',M('SUBTRACT',1,mul),M('SUBTRACT',1,nz))
    seed=M('MULTIPLY_ADD',oi.outputs['Random'],57.3,M('MULTIPLY',ax,3.7))
    cv=N('ShaderNodeCombineXYZ');L(iu,cv.inputs[0]);L(iv,cv.inputs[1]);L(seed,cv.inputs[2])
    wn=N('ShaderNodeTexWhiteNoise');wn.noise_dimensions='3D';L(cv.outputs[0],wn.inputs['Vector']);sc_=N('ShaderNodeSeparateColor');L(wn.outputs['Color'],sc_.inputs[0])
    tn=MIX(nt,M('MULTIPLY',sc_.outputs[1],.35),tint,tuple(c*.72 for c in tint))      # cam tonu panelden panele oynar
    # normal: her cam panel birkaç derece farklı bakar + kayıt/spandrel kabartısı (pahlı kenar)
    ge=N('ShaderNodeNewGeometry');of=N('ShaderNodeVectorMath');of.operation='SUBTRACT';L(wn.outputs['Color'],of.inputs[0]);of.inputs[1].default_value=(.5,.5,.5);s2=N('ShaderNodeVectorMath');s2.operation='SCALE';L(of.outputs[0],s2.inputs[0]);L(M('MULTIPLY',cam,.035),s2.inputs['Scale'])
    ad=N('ShaderNodeVectorMath');L(ge.outputs['Normal'],ad.inputs[0]);L(s2.outputs[0],ad.inputs[1]);nr=N('ShaderNodeVectorMath');nr.operation='NORMALIZE';L(ad.outputs[0],nr.inputs[0])
    eu=M('MULTIPLY',M('MINIMUM',M('SUBTRACT',fu,mw),M('SUBTRACT',1,fu)),fw);ev=M('MULTIPLY',M('MINIMUM',M('SUBTRACT',fv,sp),M('SUBTRACT',1,fv)),fh)
    hgt=M('SUBTRACT',1,M('MINIMUM',M('MAXIMUM',M('DIVIDE',M('MINIMUM',eu,ev),.04),0),1))
    bp=N('ShaderNodeBump');bp.inputs['Strength'].default_value=1;bp.inputs['Distance'].default_value=.045;L(M('MULTIPLY',hgt,M('SUBTRACT',1,nz)),bp.inputs['Height']);L(nr.outputs[0],bp.inputs['Normal']);L(bp.outputs[0],P.inputs['Normal'])
    # ---- oda (rw panel genişliğinde, dep metre derin) ----
    UR=M('DIVIDE',U,rw);fur=M('FRACT',UR);iur=M('FLOOR',UR)
    cr=N('ShaderNodeCombineXYZ');L(iur,cr.inputs[0]);L(iv,cr.inputs[1]);L(M('ADD',seed,19.19),cr.inputs[2])
    wr=N('ShaderNodeTexWhiteNoise');wr.noise_dimensions='3D';L(cr.outputs[0],wr.inputs['Vector']);rc=N('ShaderNodeSeparateColor');L(wr.outputs['Color'],rc.inputs[0]);r0,r1,r2=rc.outputs[0],rc.outputs[1],rc.outputs[2];r3=wr.outputs['Value']
    si=N('ShaderNodeSeparateXYZ');L(ge.outputs['Incoming'],si.inputs[0])
    du=M('ADD',M('DIVIDE',M('MULTIPLY',M('ADD',M('MULTIPLY',si.outputs[0],ay),M('MULTIPLY',si.outputs[1],ax)),-1),fw*rw),1e-6)
    dv=M('ADD',M('DIVIDE',M('MULTIPLY',si.outputs[2],-1),fh),1e-6)
    dw=M('DIVIDE',M('MAXIMUM',M('ADD',M('MULTIPLY',si.outputs[0],sn.outputs[0]),M('MULTIPLY',si.outputs[1],sn.outputs[1])),.03),dep)
    tu=M('DIVIDE',M('SUBTRACT',M('GREATER_THAN',du,0),fur),du);tv=M('DIVIDE',M('SUBTRACT',M('GREATER_THAN',dv,0),fv),dv);tw=M('DIVIDE',1,dw)
    t=M('MINIMUM',tu,M('MINIMUM',tv,tw));hu=M('MULTIPLY_ADD',t,du,fur);hv=M('MULTIPLY_ADD',t,dv,fv);hw=M('MULTIPLY',t,dw)
    isS=M('LESS_THAN',tu,M('MINIMUM',tv,tw));isC=M('LESS_THAN',tv,M('MINIMUM',tu,tw));up=M('GREATER_THAN',dv,0);isB=M('SUBTRACT',1,M('MAXIMUM',isS,isC))
    grad=M('MULTIPLY_ADD',hv,.55,.45)
    kapi=M('MULTIPLY',M('LESS_THAN',M('ABSOLUTE',M('SUBTRACT',hu,M('MULTIPLY_ADD',r1,.5,.25))),.11),M('LESS_THAN',hv,.6))          # arka duvarda kapı/dolap
    pano=M('MULTIPLY',M('LESS_THAN',M('ABSOLUTE',M('SUBTRACT',hu,M('MULTIPLY_ADD',r2,.5,.25))),.16),M('LESS_THAN',M('ABSOLUTE',M('SUBTRACT',hv,.6)),.13))   # pano/ekran
    arka=M('MULTIPLY',M('MULTIPLY',grad,.5),M('ADD',M('SUBTRACT',1,M('MULTIPLY',kapi,.7)),M('MULTIPLY',pano,M('MULTIPLY',r0,1.2))))
    if raf:          # vitrin: arka duvarda raf + renkli ürün blokları
        cb=N('ShaderNodeCombineXYZ');L(M('FLOOR',M('MULTIPLY',hu,rw*3.5)),cb.inputs[0]);L(M('FLOOR',M('MULTIPLY',hv,5)),cb.inputs[1]);L(M('ADD',M('MULTIPLY',iur,3.1),seed),cb.inputs[2]);wb=N('ShaderNodeTexWhiteNoise');wb.noise_dimensions='3D';L(cb.outputs[0],wb.inputs['Vector'])
        arka=M('MULTIPLY',M('MULTIPLY_ADD',wb.outputs['Value'],.8,.3),M('MULTIPLY',M('MULTIPLY_ADD',M('GREATER_THAN',M('FRACT',M('MULTIPLY',hv,5)),.14),.75,.25),.75))
    yan=M('MULTIPLY',grad,.34)
    arm=M('MULTIPLY',M('LESS_THAN',M('ABSOLUTE',M('SUBTRACT',M('FRACT',M('MULTIPLY_ADD',hw,3.5,.3)),.5)),.09),M('LESS_THAN',M('ABSOLUTE',M('SUBTRACT',M('FRACT',M('MULTIPLY',hu,rw*.8)),.5)),.38))   # tavanda armatür sıraları
    tavan=M('MULTIPLY_ADD',arm,4.5,.42)
    val=MIX(nt,isC,MIX(nt,isS,arka,yan),MIX(nt,up,(.1,.1,.1),tavan))
    sv=N('ShaderNodeSeparateColor');L(val,sv.inputs[0]);val=M('MULTIPLY',sv.outputs[0],M('SUBTRACT',1,M('MULTIPLY',hw,.4)))
    # mobilya / insan silüeti: oda içindeki ara düzlem (parallax)
    tp=M('DIVIDE',.34,dw);pu=M('MULTIPLY_ADD',tp,du,fur);pv=M('MULTIPLY_ADD',tp,dv,fv)
    cf2=N('ShaderNodeCombineXYZ');L(M('FLOOR',M('MULTIPLY',pu,rw*2.3)),cf2.inputs[0]);L(M('MULTIPLY_ADD',iur,7.7,iv),cf2.inputs[1]);L(seed,cf2.inputs[2]);wf2=N('ShaderNodeTexWhiteNoise');wf2.noise_dimensions='3D';L(cf2.outputs[0],wf2.inputs['Vector'])
    mob=M('MULTIPLY',M('LESS_THAN',tp,t),M('LESS_THAN',pv,M('MULTIPLY_ADD',M('POWER',wf2.outputs['Value'],3),.34,.15)))
    val=M('MULTIPLY',val,M('SUBTRACT',1,M('MULTIPLY',mob,.9)))
    # stor: odaya göre yükseklik, panelden panele küçük fark
    fvw=M('DIVIDE',M('SUBTRACT',fv,sp),1-sp);bh=M('ADD',M('MULTIPLY',M('MAXIMUM',M('SUBTRACT',r2,.55),0),1.7),M('MULTIPLY',M('SUBTRACT',sc_.outputs[2],.5),.07))
    stor=M('GREATER_THAN',fvw,M('SUBTRACT',1,bh));sv_=M('MULTIPLY_ADD',M('SINE',M('MULTIPLY',fv,fh*55)),.06,.5)
    val=MIX(nt,stor,val,sv_);sv2=N('ShaderNodeSeparateColor');L(val,sv2.inputs[0]);val=sv2.outputs[0]
    # hangi odalar yanıyor: kat kat doluluk + oda rastgeleliği
    cf=N('ShaderNodeCombineXYZ');L(iv,cf.inputs[1]);L(M('MULTIPLY_ADD',oi.outputs['Random'],91.7,M('MULTIPLY',ax,5.3)),cf.inputs[2]);wf_=N('ShaderNodeTexWhiteNoise');wf_.noise_dimensions='3D';L(cf.outputs[0],wf_.inputs['Vector'])
    pe=M('MULTIPLY',M('MULTIPLY_ADD',M('MULTIPLY',wf_.outputs['Value'],wf_.outputs['Value']),2.3,.22),litp)
    lit=M('MULTIPLY',M('LESS_THAN',M('FRACT',M('MULTIPLY',r0,5.17)),pe),cam)
    # renk sıcaklığı: çoğu ılık beyaz, bir kısmı soğuk, azı kehribar; bazı odalarda renkli arka duvar
    rt=M('FRACT',M('MULTIPLY',r1,13.7));sic=MIX(nt,M('GREATER_THAN',rt,.9),MIX(nt,M('GREATER_THAN',rt,.66),(1,.8,.56),(.72,.87,1)),(1,.56,.24))
    hs=N('ShaderNodeCombineColor');hs.mode='HSV';L(r0,hs.inputs[0]);hs.inputs[1].default_value=.5 if not raf else .28;hs.inputs[2].default_value=1
    ren=MIX(nt,M('MULTIPLY',M('MULTIPLY',isB,M('GREATER_THAN',r2,.72 if not raf else .3)),M('SUBTRACT',1,stor)),sic,hs.outputs[0]);L(ren,P.inputs['Emission Color'])
    L(M('MULTIPLY',M('MULTIPLY',lit,val),M('MULTIPLY',M('MULTIPLY_ADD',M('MULTIPLY',r3,r3),1.1,.4),lits)),P.inputs['Emission Strength'])
    cam0=MIX(nt,M('MULTIPLY',stor,.8),tn,(.42,.41,.39))
    base=MIX(nt,nz,MIX(nt,mul,MIX(nt,lit,cam0,(.05,.035,.02)),frame),(.16,.16,.155));L(base,P.inputs['Base Color'])
    L(M('MULTIPLY',M('MULTIPLY',cam,M('SUBTRACT',1,lit)),M('SUBTRACT',1,M('MULTIPLY',stor,.8))),P.inputs['Metallic']);L(M('MAXIMUM',M('MULTIPLY_ADD',mul,.38,rough),M('MULTIPLY',nz,.85)),P.inputs['Roughness'])
    L(lit,P.inputs['Coat Weight']);P.inputs['Coat Roughness'].default_value=.03          # yanan odanın önünde de cam yansıması
    try:m.cycles.emission_sampling='NONE'
    except Exception as e:print('es',e)
    return m
CAMLAR=[cephe('cam_mavi',(.5,.66,.8),1.5,3.6,.16,2.2),cephe('cam_turkuaz',(.38,.6,.62),1.8,3.9,.13,2.2,frame=(.4,.4,.39)),cephe('cam_bronz',(.72,.56,.38),1.5,3.6,.18,2.2,frame=(.2,.15,.1)),
        cephe('cam_koyu',(.27,.31,.38),1.2,3.6,.2,2.4,mw=.1,frame=(.05,.055,.06)),cephe('cam_gumus',(.74,.79,.84),2.0,4.0,.12,2.2,sp=.3,frame=(.5,.5,.5)),cephe('cam_yesil',(.42,.62,.52),1.5,3.3,.15,2.2,mw=.05)]
PODM=cephe('vitrin',(.3,.27,.22),3.0,4.6,.55,2.1,mw=.05,sp=.13,frame=(.16,.15,.14),rough=.1,rw=2,dep=8,raf=1)
BETON=pbr('beton',(.3,.3,.29),.8);METAL=pbr('metal',(.5,.51,.53),.35,1);KOYU=pbr('koyumetal',(.06,.065,.07),.4,1)
IKAZ=pbr('ikaz',(1,.03,.02),.3,0,60);LAMBA=pbr('lamba',(1,.76,.48),.3,0,LAMBAE)
def es_kapat(*ms):
    for m in ms:
        try:m.cycles.emission_sampling='NONE'
        except Exception:pass
es_kapat(IKAZ)
# ---- instancing için ortak mesh'ler ----
def bm_mesh(name,build,mats):
    bm=bmesh.new();build(bm);me=bpy.data.meshes.new(name);bm.to_mesh(me);bm.free()
    for m in mats:me.materials.append(m)
    return me
def cube(bm,a,b,mi=0):
    r=bmesh.ops.create_cube(bm,size=1,matrix=Matrix.Translation([(a[i]+b[i])/2 for i in range(3)])@Matrix.Diagonal((b[0]-a[0],b[1]-a[1],b[2]-a[2],1)))
    for v in r['verts']:
        for f in v.link_faces:f.material_index=mi
def cone(bm,r1,r2,h,z0,mi=0,x=0,y=0,seg=8):
    r=bmesh.ops.create_cone(bm,cap_ends=True,segments=seg,radius1=r1,radius2=r2,depth=h,matrix=Matrix.Translation((x,y,z0+h/2)))
    for v in r['verts']:
        for f in v.link_faces:f.material_index=mi;f.smooth=True
KLIMA=bm_mesh('klima',lambda bm:(cube(bm,(-1.1,-.75,0),(1.1,.75,1.3)),cube(bm,(-.8,-.5,1.3),(.8,.5,1.5),1)),[METAL,KOYU])
def _direk(bm):cone(bm,.17,.06,20,0);r=bmesh.ops.create_icosphere(bm,subdivisions=1,radius=.4,matrix=Matrix.Translation((0,0,20.3)));[setattr(f,'material_index',1) for v in r['verts'] for f in v.link_faces]
ANTEN=bm_mesh('anten',_direk,[METAL,IKAZ])
LAMEL=bm_mesh('lamel',lambda bm:cube(bm,(-.07,-.35,0),(.07,.35,1)),[KOYU])
def _lamba(bm):
    cone(bm,.11,.07,10,0);cube(bm,(-.06,-2.0,9.9),(.06,2.0,10.02))
    for s in(-1,1):cube(bm,(-.45,s*2.0-.2,9.86),(.45,s*2.0+.2,9.98));cube(bm,(-.38,s*2.0-.15,9.83),(.38,s*2.0+.15,9.86),1)
DIREK=bm_mesh('direk',_lamba,[KOYU,LAMBA])
YAP=pbr('yaprak',(.035,.085,.016),.65);addbump(YAP,7,4,7,.08);KAB=pbr('kabuk',(.07,.05,.035),.9)
def _agac(seed):
    def b(bm):
        r=random.Random(seed);cone(bm,.15,.08,2.6,0,1)
        for i in range(9):
            q=bmesh.ops.create_icosphere(bm,subdivisions=2,radius=r.uniform(.55,1.0),matrix=Matrix.Translation((r.uniform(-1,1),r.uniform(-1,1),r.uniform(2.7,5.0))))
            for v in q['verts']:
                v.co+=Vector((r.uniform(-.2,.2),r.uniform(-.2,.2),r.uniform(-.2,.2)))
                for f in v.link_faces:f.material_index=0;f.smooth=True
    return bm_mesh('agac',b,[YAP,KAB])
AGAC=[_agac(i) for i in range(4)]
def agac(x,y,s=1):
    o=obj('agac',R.choice(AGAC),dunya,(x,y,.12));k=s*R.uniform(.85,1.25);o.scale=(k,k,k*R.uniform(.9,1.15));o.rotation_euler=(0,0,R.uniform(0,6.28))
# ---- gökdelen üretici ----
KULELER=[]
def kule(cx,yf,sg,w,d,h,gm,style,pod=True,detail=True):
    cy=yf+sg*d/2;ph=R.uniform(8,13) if pod else 0;P=[];top=h;a,b,c,e=-w/2,w/2,-d/2,d/2
    if pod:P.append((a-2.5,b+2.5,c-2.5,e+2.5,0,ph,ph,1));P.append((a-2.9,b+2.9,c-2.9,e+2.9,ph,ph+.5,ph+.5,2))
    if style==0:
        P.append((a,b,c,e,ph,h,h,0));k=R.uniform(4,9);P.append((a+3,b-3,c+3,e-3,h,h+k,h+k,0));top=h+k
    elif style==1:
        hs=h*R.uniform(.55,.75);i=w*.15;P.append((a,b,c,e,ph,hs,hs,0));P.append((a+i,b-i,c+i,e-i,hs,h,h,0))
        if R.random()<.5:j=w*.3;P.append((a+j,b-j,c+j,e-j,h,h+h*.12,h+h*.12,0));top=h*1.12
    elif style==2:
        sl=w*R.uniform(.3,.55);za,zb=(h,h-sl) if R.random()<.5 else (h-sl,h);P.append((a,b,c,e,ph,za,zb,0));top=min(za,zb)
    else:
        h2=h*R.uniform(.72,.9);g=w*.05;P.append((a,-g,c,e,ph,h,h,0));P.append((g,b,c+2,e-2,ph,h2,h2,0));P.append((-g,g,c+4,e-4,ph,h2*.96,h2*.96,2))
    o=parts_mesh('kule',P,[gm,PODM,BETON],dunya,(cx,cy,0));KULELER.append(dict(o=o,cx=cx,cy=cy,yf=yf,sg=sg,w=w,d=d,h=h,top=top,ph=ph,style=style,detail=detail,gm=gm,P=list(P)))
    if not detail:return o
    if style!=2:
        for _ in range(R.randint(2,6)):
            k=obj('klima',KLIMA,o,(R.uniform(a+5,b-5)*(.45 if style in(1,3) else 1)-(w*.27 if style==3 else 0),R.uniform(c+5,e-5)*.6,top if style!=3 else h));k.rotation_euler=(0,0,R.choice((0,1.5708)))
    if h>105 or R.random()<.3:
        k=obj('anten',ANTEN,o,(-w*.27 if style==3 else 0,0,top if style!=3 else h));s=R.uniform(.7,1.5);k.scale=(s,s,s)
    if style in(0,1) and R.random()<.45:            # cephe lamelleri
        hz=h if style==0 else hs
        for i in range(int(w/3)):
            for yy in(c-.32,e+.32):
                k=obj('lamel',LAMEL,o,(a+1.5+3*i,yy,ph+.5));k.scale=(1,1,hz-ph-.5)
    return o
def sira(y0,sg,wr,gr,dr,hr,tall=.12,x0=XA-40,x1=XB+140,detail=True,meydan=0):
    x=x0
    while x<x1:
        if R.random()<meydan:            # boş parsel: küçük meydan, arkadaki kuleler ve gök görünür
            g=R.uniform(40,58)
            for _ in range(5):agac(x+R.uniform(4,g-4),y0+R.uniform(4,26),1.3)
            x+=g;continue
        w=R.uniform(*wr);h=R.uniform(*hr) if R.random()>tall else R.uniform(hr[1],hr[1]*1.45);kule(x+w/2,y0,sg,w,R.uniform(*dr),h,R.choice(CAMLAR),R.choice((0,0,1,1,2,3)),detail=detail);x+=w+R.uniform(*gr)
sira(25,1,(22,38),(9,26),(24,36),(42,135),meydan=.13)
sira(78,1,(26,42),(10,30),(28,40),(90,200))
sira(150,1,(30,50),(20,60),(30,45),(80,230),detail=False)
sira(235,1,(34,56),(30,80),(30,45),(110,260),detail=False)
# kamera tarafı: alçak yapılar + 3 uzun kule + çok uzakta ufuk silueti (camlara yansısın)
x=XA
while x<XB+100:
    w=R.uniform(14,30);parts_mesh('alcak',[(-w/2,w/2,-8,8,0,hh:=R.uniform(4,7),hh,0),(-w/2-.4,w/2+.4,-8.4,8.4,hh,hh+.4,hh+.4,1)],[PODM,BETON],dunya,(x+w/2,-42,0));x+=w+R.uniform(8,26)
for xt,hh in((140,150),(520,135),(850,165)):kule(xt,-60,-1,22,30,hh,R.choice(CAMLAR),R.choice((0,1)))
x=XA-200
while x<XB+300:
    w=R.uniform(30,60);kule(x,-400,-1,w,40,R.uniform(40,100),R.choice(CAMLAR),0,pod=False,detail=False);x+=w+R.uniform(30,90)
# ---- ağaç ve direk örnekleri ----
x=XA
while x<XB+100:
    obj('direk',DIREK,dunya,(x,3.7,.15));obj('direk',DIREK,dunya,(x+15,-10.4,.15));agac(x+R.uniform(9,12),3.7,.8);agac(x+R.uniform(18,21),3.7,.8);x+=30
x=XA
while x<XB+100:agac(x,R.uniform(-17.5,-16),.95);x+=R.uniform(16,34)
x=XA
while x<XB+100:agac(x,19.6,1.1);x+=R.uniform(9,16)
x=XA+15
while x<XB+100:
    o=obj('direk',DIREK,dunya,(x,20.4,.15));o.scale=(1,.6,.8);x+=30
# ---- karşı yolda akan arabalar (-x yönüne) ----
FARM=pbr('far',(1,.95,.85),.2,0,45);STOPM=pbr('stop',(1,.03,.01),.2,0,12);ACAM=pbr('acam',(.02,.025,.03),.05,0,0,None,0);LAS=pbr('alastik',(.012,.012,.013),.8)
def _araba(bm):
    cube(bm,(-2.2,-.9,.3),(2.2,.9,.92),0);cube(bm,(-1.15,-.8,.92),(1.0,.8,1.45),1)
    for x in(-1.4,1.4):
        for s in(-1,1):cube(bm,(x-.34,s*.93-.12,0),(x+.34,s*.93+.12,.68),2)
    for s in(-1,1):cube(bm,(-2.22,s*.6-.22,.62),(-2.19,s*.6+.22,.78),3);cube(bm,(2.19,s*.6-.25,.66),(2.22,s*.6+.25,.8),4)
es_kapat(FARM,STOPM)
ARABA=bm_mesh('araba',_araba,[pbr('boya0',(.6,.6,.62),.3,.6,coat=.5),ACAM,LAS,FARM,STOPM])
bv=ARABA  # kenarları yumuşat
BOYA=[pbr('boya%d'%(i+1),c,.28,.5,coat=.6) for i,c in enumerate(((.75,.75,.77),(.02,.02,.025),(.25,.26,.28),(.45,.02,.02),(.03,.08,.3),(.6,.55,.45)))]
arabalar=[]
for y,vc in((7.1,.78),(10.75,.86),(14.35,.7)):
    x=XA-100+R.uniform(0,40)
    while x<XB+500:
        o=obj('dunya_araba',ARABA,dunya,(x,y+R.uniform(-.25,.25),0));o.material_slots[0].link='OBJECT';o.material_slots[0].material=R.choice(BOYA);s=R.uniform(.92,1.08);o.scale=(s,1,R.uniform(.95,1.2))
        for f,xx in((0,x),(100,x-vc*100)):o.location.x=xx;o.keyframe_insert('location',frame=f)
        arabalar.append(o);x+=R.uniform(18,58)
# ================= IŞIK + GÖK =================
sd=Vector((math.cos(AZ)*math.cos(EL),math.sin(AZ)*math.cos(EL),math.sin(EL)))
sun=bpy.data.lights.new('gunes','SUN');sun.energy=SUNE;sun.color=(.55,.68,1);sun.angle=math.radians(8);so=obj('gunes',sun);so.rotation_euler=Vector((.25,-.5,.83)).to_track_quat('Z','Y').to_euler()
w=bpy.data.worlds.new('w');sc.world=w;w.use_nodes=True;wn=w.node_tree;bg=wn.nodes['Background'];Wn=wn.nodes.new;lk=wn.links.new
sky=Wn('ShaderNodeTexSky');sky.sky_type='MULTIPLE_SCATTERING';sky.sun_disc=False;sky.sun_elevation=EL;sky.sun_rotation=math.pi/2-AZ     # doğrulandı: yön=(sin r,cos r)
try:sky.aerosol_density=2.2;sky.ozone_density=1.6;sky.air_density=1.15
except Exception as e:print('sky',e)
tc=Wn('ShaderNodeTexCoord');sep=Wn('ShaderNodeSeparateXYZ');lk(tc.outputs['Generated'],sep.inputs[0])
zz=MN(wn,'DIVIDE',1.0,MN(wn,'ADD',MN(wn,'MAXIMUM',sep.outputs[2],0),.16));pj=Wn('ShaderNodeVectorMath');pj.operation='SCALE';lk(tc.outputs['Generated'],pj.inputs[0]);lk(zz,pj.inputs['Scale'])
cn=Wn('ShaderNodeTexNoise');cn.inputs['Scale'].default_value=1.15;cn.inputs['Detail'].default_value=8;cn.inputs['Roughness'].default_value=.62;lk(pj.outputs[0],cn.inputs['Vector'])
cr=Wn('ShaderNodeValToRGB');cr.color_ramp.elements[0].position=.5;cr.color_ramp.elements[0].color=(0,0,0,1);cr.color_ramp.elements[1].position=.72;cr.color_ramp.elements[1].color=(1,1,1,1);lk(cn.outputs[0],cr.inputs[0])
dot=Wn('ShaderNodeVectorMath');dot.operation='DOT_PRODUCT';dot.inputs[1].default_value=tuple(sd);lk(tc.outputs['Generated'],dot.inputs[0]);g=MN(wn,'POWER',MN(wn,'MAXIMUM',dot.outputs['Value'],0),2.0)
tint=MIX(wn,g,(.62,.5,.6),(2.6,1.45,.85));cl=Wn('ShaderNodeMixRGB');cl.blend_type='MULTIPLY';cl.inputs[0].default_value=1;lk(sky.outputs[0],cl.inputs[1]);lk(tint,cl.inputs[2])
fac=MN(wn,'MULTIPLY',cr.outputs[0],MN(wn,'GREATER_THAN',sep.outputs[2],0));fin=MIX(wn,MN(wn,'MULTIPLY',fac,.85),sky.outputs[0],cl.outputs[0]);# GECE: lacivert gök, ufukta şehir ışığı, bulut altları hafif aydınlık
gz=Wn('ShaderNodeMapRange');gz.interpolation_type='SMOOTHSTEP';gz.inputs[1].default_value=-.02;gz.inputs[2].default_value=.55;lk(sep.outputs[2],gz.inputs[0])
gece=MIX(wn,gz.outputs[0],(.085,.05,.04),(.0035,.007,.022));bul=MIX(wn,MN(wn,'MULTIPLY',fac,.55),gece,(.06,.042,.045));lk(bul,bg.inputs[0]);bg.inputs[1].default_value=1.0
# ================= ATMOSFER: uzaklık sisi (hacimsiz) =================
SISR=(.016,.013,.016)
def sis(m,k=.0021,cap=.9):
    nt=m.node_tree;out=next((n for n in nt.nodes if n.type=='OUTPUT_MATERIAL'),None)
    if not out or not out.inputs['Surface'].links:return
    src=out.inputs['Surface'].links[0].from_socket;cd=nt.nodes.new('ShaderNodeCameraData');f=MN(nt,'MINIMUM',MN(nt,'SUBTRACT',1,MN(nt,'EXPONENT',MN(nt,'MULTIPLY',cd.outputs['View Distance'],-k))),cap)
    em=nt.nodes.new('ShaderNodeEmission');em.inputs[0].default_value=(*SISR,1);mx=nt.nodes.new('ShaderNodeMixShader');nt.links.new(f,mx.inputs[0]);nt.links.new(src,mx.inputs[1]);nt.links.new(em.outputs[0],mx.inputs[2]);nt.links.new(mx.outputs[0],out.inputs['Surface'])
# ek detay modülleri (varsa): detay_sokak.py -> ekle(G); G = bu dosyanın globals() sözlüğü
for _mod in('detay_kule','detay_sokak'):
    try:
        if os.path.exists(os.path.join(D,_mod+'.py')):__import__(_mod).ekle(globals())
    except Exception:
        import traceback;traceback.print_exc()
for m in MATS:sis(m)
# ================= PARÇACIK: teker tozu =================
def tozmat(i):
    m=bpy.data.materials.new('t%d'%i);m.use_nodes=True;n=m.node_tree;n.nodes.clear();Nn=n.nodes.new;o=Nn('ShaderNodeOutputMaterial');tr=Nn('ShaderNodeBsdfTransparent');e=Nn('ShaderNodeBsdfDiffuse');mx=Nn('ShaderNodeMixShader');c=Nn('ShaderNodeTexCoord');g=Nn('ShaderNodeTexGradient');g.gradient_type='SPHERICAL';z=Nn('ShaderNodeTexNoise');z.inputs['Scale'].default_value=2.0;z.inputs['Detail'].default_value=6;mu=Nn('ShaderNodeMath');mu.operation='MULTIPLY';oi=Nn('ShaderNodeObjectInfo');m2=Nn('ShaderNodeMath');m2.operation='MULTIPLY';ad=Nn('ShaderNodeVectorMath');ad.inputs[1].default_value=(i*3.1,i*1.7,0)
    n.links.new(c.outputs['Object'],g.inputs[0]);n.links.new(c.outputs['Object'],ad.inputs[0]);n.links.new(ad.outputs[0],z.inputs['Vector']);n.links.new(g.outputs[1],mu.inputs[0]);n.links.new(z.outputs[0],mu.inputs[1]);n.links.new(mu.outputs[0],m2.inputs[0]);n.links.new(oi.outputs['Alpha'],m2.inputs[1]);n.links.new(m2.outputs[0],mx.inputs[0]);n.links.new(tr.outputs[0],mx.inputs[1]);n.links.new(e.outputs[0],mx.inputs[2]);n.links.new(mx.outputs[0],o.inputs[0]);e.inputs[0].default_value=(.8,.7,.6,1);return m
TM=[tozmat(i) for i in range(5)];toz=[];TN=24
for i in range(54):
    me=bpy.data.meshes.new('t');me.from_pydata([(-1,0,-1),(1,0,-1),(1,0,1),(-1,0,1)],[],[(0,1,2,3)]);me.materials.append(TM[i%5]);o=obj('toz',me);o.visible_shadow=False;wo,wx,s=wheels[i%len(wheels)];toz.append((o,R.random(),wx,s*1.09,R.random(),R.random()))
# ================= KAMERA =================
cam=bpy.data.cameras.new('c');cobj=obj('c',cam);sc.camera=cobj;cam.sensor_fit='VERTICAL';cam.sensor_height=36;cam.clip_end=4000
# ad: (konum0, konum1, hedef0, hedef1, mm, roll, f-stop)   — 0. kareden 75. kareye doğrusal
KAM={'iz':   ((-4.6,-8.2,1.4),(4.2,-8.2,1.4),(-4.6,0,3.3),(4.2,0,3.3),22,-.025,4),      # NAKARAT: yandan kayan takip
     'yan':  ((-1.2,-13.0,1.25),(1.6,-13.0,1.25),(.2,0,4.3),(.4,0,4.3),21,.02,5.6),          # tam yandan geniş
     'arka': ((-10.2,-2.9,1.05),(-9.6,-3.3,1.1),(-2.5,0,2.0),(-2.5,0,2.0),22,.03,3.5),            # arka-yan alçak 3/4
     'teker':((-5.9,-3.3,.42),(-5.4,-3.1,.45),(-2.9,-1.1,.6),(-2.9,-1.1,.6),32,-.06,2.2),    # arka tekerlek yakın
     'on':   ((11.6,-3.7,.8),(10.2,-3.3,.85),(4.5,0,1.9),(4.5,0,1.9),24,.05,5.6),            # önden alçak 3/4
     'ust':  ((-17,-10,17),(-11,-9,14),(2,0,1),(2,0,1),28,0,8)}                               # drone üst-arka
p0,p1,t0,t1,lens,roll,fst=KAM[CAM];cam.lens=lens;cobj.rotation_mode='QUATERNION';cam.dof.use_dof=True;cam.dof.aperture_fstop=fst
def kam_kur(f):
    t=f/75;p=Vector(p0).lerp(Vector(p1),t);tg=Vector(t0).lerp(Vector(t1),t);cobj.location=p
    cobj.rotation_quaternion=((tg-p).to_track_quat('-Z','Y').to_matrix().to_4x4()@Euler((0,0,roll)).to_matrix().to_4x4()).to_quaternion();return (tg-p).length
for f in range(min(frames)-1,max(frames)+2):
    dd=kam_kur(f);cobj.keyframe_insert('location',frame=f);cobj.keyframe_insert('rotation_quaternion',frame=f)
cam.dof.focus_distance=dd if CAM!='iz' else 7.0
dol=bpy.data.lights.new('dolgu','SUN');dol.energy=DOLGU;dol.color=(.7,.8,1);dol.angle=math.radians(20)
try:dol.use_shadow=False
except Exception:pass
do=obj('dolgu',dol,cobj);do.visible_glossy=False
# ================= HAREKET =================
for f in(0,100):
    dunya.location=(-(X0+VEL*f),0,0);dunya.keyframe_insert('location',frame=f)
def lin(ob):
    a=ob.animation_data.action
    try:fcs=list(a.fcurves)
    except AttributeError:fcs=[fc for l in a.layers for s in l.strips for cb in s.channelbags for fc in cb.fcurves]
    for fc in fcs:
        fc.extrapolation='LINEAR'
        for kp in fc.keyframe_points:kp.interpolation='LINEAR'
bus3d.lin_all();lin(cobj)
for o in arabalar:lin(o)
def toz_kur(f):
    cp=cobj.matrix_world.translation
    for o,ph,wx,wy,r1,r2 in toz:
        life=(f/TN+ph)%1;o.location=(wx-.35-life*(5.5+3*r2),wy+(r1-.5)*.5,.15+life*(.6+r1*.9));k=.3+life*(1.5+r2);o.scale=(k,k,k)
        o.rotation_euler=(cp-o.location).to_track_quat('-Y','Z').to_euler();o.color=(1,1,1,min(1,life*7)*(1-life)**1.4*.12)
# ================= RENDER =================
r=sc.render;r.engine='CYCLES';r.resolution_x,r.resolution_y=W,H;r.fps=30;r.use_motion_blur=True;r.motion_blur_shutter=.45;r.use_persistent_data=True
c=sc.cycles;c.device='CPU';c.samples=SPP;c.use_denoising=True;c.max_bounces=5;c.diffuse_bounces=2;c.glossy_bounces=3;c.transmission_bounces=2;c.volume_bounces=0;c.transparent_max_bounces=96;c.use_adaptive_sampling=False;c.sample_clamp_indirect=5;c.sample_clamp_direct=40
try:c.use_fast_gi=True;c.ao_bounces_render=2;sc.world.light_settings.distance=4;sc.world.light_settings.ao_factor=.85   # ambient occlusion
except Exception as e:print('ao',e)
sc.view_settings.view_transform='AgX';sc.view_settings.look='AgX - Punchy';sc.view_settings.exposure=POZ;r.image_settings.file_format='PNG'
import time
try:
    import ekran;ekran.ac(sc)          # ekran kartı (OptiX/CUDA) varsa ona geç
except Exception as e:print('ekran',e)
for f in frames:
    r.filepath=os.path.join(OUT,f'{CAM}_{f:03d}.png')
    if os.path.exists(r.filepath):continue          # yarıda kalırsa kaldığı yerden sürer
    t=time.time();ct=sum(os.times()[:2]);sc.frame_set(f);toz_kur(f);bpy.ops.render.render(write_still=True);print('KARE',f,'%.1f sn'%(time.time()-t),'(bos makinede ~%.1f sn)'%((sum(os.times()[:2])-ct)/4),flush=True)
