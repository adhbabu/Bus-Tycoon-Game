# Gerçek 3B otobüs: profil kesitlerinden gövde, boolean davlumbaz, 3B tekerlek, ayna, IK süspansiyon
import bpy,bmesh,math,json,os
from mathutils import Vector
def build_bus(D,N=24,rad=12*math.pi,FMAX=None,BAS=.055):
    sc=bpy.context.scene;col=sc.collection;M=json.load(open(D+'meta.json'));Y=M['yan'];PX=Y['PX'];IW,IH=Y['IW'],Y['IH'];L=IW/PX;HH=IH/PX;W=2.55;ZR=Y['roof_z'];ZB=Y['bot_z']
    def obj(n,me,par=None):
        o=bpy.data.objects.new(n,me);col.objects.link(o);o.parent=par;return o
    root=obj('otobus',None);govde=obj('govde_kok',None,root)
    def MN(nt,op,a,b=None):
        n=nt.nodes.new('ShaderNodeMath');n.operation=op
        for k,v in enumerate((a,b)):
            if v is None:continue
            if isinstance(v,(int,float)):n.inputs[k].default_value=v
            else:nt.links.new(v,n.inputs[k])
        return n.outputs[0]
    # ---------- malzeme: üç yönden izdüşüm, karartma cam, PBR boya ----------
    m=bpy.data.materials.new('govde');m.use_nodes=True;nt=m.node_tree;P=nt.nodes['Principled BSDF'];Nn=nt.nodes.new;lk=nt.links.new
    tc=Nn('ShaderNodeTexCoord');sp=Nn('ShaderNodeSeparateXYZ');lk(tc.outputs['Object'],sp.inputs[0]);sn=Nn('ShaderNodeSeparateXYZ');lk(tc.outputs['Normal'],sn.inputs[0])
    def load(f,nc=False):
        im=bpy.data.images.load(D+f)
        if nc:im.colorspace_settings.name='Non-Color'
        im.alpha_mode='CHANNEL_PACKED'
        return im
    def proj(imgs,a,b,su,ou,sv,ov):
        c=Nn('ShaderNodeCombineXYZ');lk(sp.outputs[a],c.inputs[0]);lk(sp.outputs[b],c.inputs[1]);mp=Nn('ShaderNodeMapping');mp.inputs['Scale'].default_value=(su,sv,1);mp.inputs['Location'].default_value=(ou,ov,0);lk(c.outputs[0],mp.inputs[0]);o=[]
        for f,nc in imgs:
            t=Nn('ShaderNodeTexImage');t.image=load(f,nc);t.extension='EXTEND';lk(mp.outputs[0],t.inputs[0]);o.append(t)
        return o
    SS=lambda f:f.replace('_g.','_s.') if os.path.exists(D+f.replace('_g.','_s.')) else f          # süslemeli kaplama varsa onu kullan
    ta,tb=proj([(SS('plaka_g.png'),0),('plaka_t.png' if os.path.exists(D+'plaka_t.png') else 'plaka_g.png',0)],0,2,1/L,.5,1/HH,0)
    yp=MN(nt,'GREATER_THAN',sp.outputs[1],0);mc_=Nn('ShaderNodeMixRGB');lk(yp,mc_.inputs[0]);lk(ta.outputs['Color'],mc_.inputs[1]);lk(tb.outputs['Color'],mc_.inputs[2])
    ma_=Nn('ShaderNodeMixRGB');lk(yp,ma_.inputs[0]);lk(ta.outputs['Alpha'],ma_.inputs[1]);lk(tb.outputs['Alpha'],ma_.inputs[2])
    class ts:outputs={'Color':mc_.outputs[0],'Alpha':ma_.outputs[0]}
    def fr(name,sign):
        q=M[name];k=(q['yt']-q['yb'])/(ZR-ZB);return proj([(SS(name+'_g.png'),0),(name+'_e.png',1)],1,2,sign*(q['x1']-q['x0'])/(W*q['w']),(q['x0']+q['x1'])/2/q['w'],-k/q['h'],1-(q['yb']-ZB*k)/q['h'])
    tf,ef=fr('on',1);tr,er_=fr('arka',-1)
    def wgt(sign):
        mu=Nn('ShaderNodeMath');mu.operation='MULTIPLY';mu.inputs[1].default_value=sign;lk(sn.outputs[0],mu.inputs[0]);r=Nn('ShaderNodeMapRange');r.interpolation_type='SMOOTHSTEP';r.inputs[1].default_value=.3;r.inputs[2].default_value=.5;lk(mu.outputs[0],r.inputs[0]);return r
    wf=wgt(1);wr=wgt(-1)
    def mix3(a,b,c,k):
        m1=Nn('ShaderNodeMixRGB');lk(wf.outputs[0],m1.inputs[0]);lk(a.outputs[k],m1.inputs[1]);lk(b.outputs[k],m1.inputs[2]);m2=Nn('ShaderNodeMixRGB');lk(wr.outputs[0],m2.inputs[0]);lk(m1.outputs[0],m2.inputs[1]);lk(c.outputs[k],m2.inputs[2]);return m2
    rk=mix3(ts,tf,tr,'Color');cam=mix3(ts,tf,tr,'Alpha')
    lk(rk.outputs[0],P.inputs['Base Color'])
    def byglass(pv,gv,sock):
        r=Nn('ShaderNodeMapRange');r.inputs[3].default_value=pv;r.inputs[4].default_value=gv;lk(cam.outputs[0],r.inputs[0]);lk(r.outputs[0],P.inputs[sock])
    byglass(.2,.015,'Roughness');byglass(.5,1.0,'Specular IOR Level');byglass(.7,0.0,'Coat Weight');P.inputs['Coat Roughness'].default_value=.03
    hsv=Nn('ShaderNodeSeparateColor');hsv.mode='HSV';lk(rk.outputs[0],hsv.inputs[0]);mt=MN(nt,'MULTIPLY',MN(nt,'MULTIPLY',MN(nt,'LESS_THAN',hsv.outputs[1],.2),MN(nt,'MULTIPLY',MN(nt,'GREATER_THAN',hsv.outputs[2],.45),MN(nt,'LESS_THAN',hsv.outputs[2],.975))),MN(nt,'SUBTRACT',1,cam.outputs[0]));lk(mt,P.inputs['Metallic'])
    bw=Nn('ShaderNodeRGBToBW');lk(rk.outputs[0],bw.inputs[0]);bs=Nn('ShaderNodeMapRange');bs.inputs[3].default_value=.32;bs.inputs[4].default_value=0;lk(cam.outputs[0],bs.inputs[0])
    bp=Nn('ShaderNodeBump');bp.inputs['Distance'].default_value=.02;lk(bs.outputs[0],bp.inputs['Strength']);lk(bw.outputs[0],bp.inputs['Height']);lk(bp.outputs[0],P.inputs['Normal'])
    e1=Nn('ShaderNodeMath');e1.operation='MULTIPLY';lk(ef.outputs[0],e1.inputs[0]);lk(wf.outputs[0],e1.inputs[1]);e2=Nn('ShaderNodeMath');e2.operation='MULTIPLY';lk(er_.outputs[0],e2.inputs[0]);lk(wr.outputs[0],e2.inputs[1])
    ec=Nn('ShaderNodeMixRGB');lk(wr.outputs[0],ec.inputs[0]);ec.inputs[1].default_value=(1,.95,.88,1);ec.inputs[2].default_value=(1,.03,.01,1)
    ea=Nn('ShaderNodeMath');ea.operation='MULTIPLY_ADD';lk(e1.outputs[0],ea.inputs[0]);ea.inputs[1].default_value=30;lk(e2.outputs[0],ea.inputs[2]);es=Nn('ShaderNodeMath');es.operation='MULTIPLY_ADD';lk(e2.outputs[0],es.inputs[0]);es.inputs[1].default_value=11;lk(ea.outputs[0],es.inputs[2])
    e3=Nn('ShaderNodeMath');e3.operation='MULTIPLY';lk(e1.outputs[0],e3.inputs[0]);e3.inputs[1].default_value=30;e4=Nn('ShaderNodeMath');e4.operation='MULTIPLY';lk(e2.outputs[0],e4.inputs[0]);e4.inputs[1].default_value=12;e5=Nn('ShaderNodeMath');lk(e3.outputs[0],e5.inputs[0]);lk(e4.outputs[0],e5.inputs[1])
    lk(ec.outputs[0],P.inputs['Emission Color']);lk(e5.outputs[0],P.inputs['Emission Strength'])
    kara=bpy.data.materials.new('davlumbaz');kara.use_nodes=True;kara.node_tree.nodes['Principled BSDF'].inputs['Base Color'].default_value=(.006,.006,.007,1);kara.node_tree.nodes['Principled BSDF'].inputs['Roughness'].default_value=.9
    # ---------- gövde ağı ----------
    prof=sorted(Y['prof']);rows=[p for i,p in enumerate(prof) if p[0]>ZR-.32 or i%3==0]
    ns,nf,re=34,31,.2;rings=[]
    def ring(z,xl,xr):
        t=min(1,max(0,(z-(ZR-re))/re));w=W/2-re*(1-math.sqrt(1-t*t))-.055*max(0,(z-2.1)/(ZR-2.1))**1.3-.03*max(0,(.6-z)/.3);xR=xl-L/2;xF=xr-L/2;rf,pf,rb,pb=.95,2.9,.38,4.2;pts=[]
        for i in range(ns):pts.append((xR+rb+(xF-rf-xR-rb)*i/(ns-1),-w,z))
        for i in range(1,nf-1):
            y=w*math.sin(-math.pi/2+math.pi*i/(nf-1));pts.append((xF-rf*(1-(1-abs(y/w)**pf)**(1/pf)),y,z))
        for i in range(ns):pts.append((xF-rf+(xR+rb-xF+rf)*i/(ns-1),w,z))
        for i in range(1,nf-1):
            y=w*math.sin(math.pi/2-math.pi*i/(nf-1));pts.append((xR+rb*(1-(1-abs(y/w)**pb)**(1/pb)),y,z))
        return pts
    for z,xl,xr in rows:rings.append(ring(z,xl,xr))
    R=len(rings[0]);vs=[p for r in rings for p in r];fs=[]
    for i in range(len(rings)-1):
        for j in range(R):fs.append((i*R+j,i*R+(j+1)%R,(i+1)*R+(j+1)%R,(i+1)*R+j))
    top=len(vs);vs.append((0,0,ZR+.004));bot=len(vs);vs.append((0,0,ZB))
    for j in range(R):fs.append(((len(rings)-1)*R+j,(len(rings)-1)*R+(j+1)%R,top));fs.append(((j+1)%R,j,bot))
    me=bpy.data.meshes.new('govde');me.from_pydata(vs,[],fs);bm=bmesh.new();bm.from_mesh(me);bmesh.ops.recalc_face_normals(bm,faces=bm.faces);bm.to_mesh(me);bm.free()
    for p in me.polygons:p.use_smooth=True
    me.materials.append(m);me.materials.append(kara);body=obj('govde',me,govde)
    # ---------- tekerlekler + davlumbaz ----------
    WX=[(1135/PX-L/2,256/PX),(1740/PX-L/2,255/PX),(4327/PX-L/2,251/PX)];ZW=.525
    las=bpy.data.materials.new('lastik');las.use_nodes=True;ln=las.node_tree;lp=ln.nodes['Principled BSDF'];lp.inputs['Base Color'].default_value=(.014,.014,.015,1);lp.inputs['Roughness'].default_value=.78
    ltc=ln.nodes.new('ShaderNodeTexCoord');lsx=ln.nodes.new('ShaderNodeSeparateXYZ');ln.links.new(ltc.outputs['Object'],lsx.inputs[0]);lcv=ln.nodes.new('ShaderNodeCombineXYZ');ln.links.new(lsx.outputs[0],lcv.inputs[0]);ln.links.new(lsx.outputs[2],lcv.inputs[2]);lvl=ln.nodes.new('ShaderNodeVectorMath');lvl.operation='LENGTH';ln.links.new(lcv.outputs[0],lvl.inputs[0]);rr=lvl.outputs['Value']
    oluk=MN(ln,'MULTIPLY',MN(ln,'GREATER_THAN',MN(ln,'SINE',MN(ln,'MULTIPLY',lsx.outputs[1],118)),.45),MN(ln,'GREATER_THAN',rr,.508))
    kab=MN(ln,'MULTIPLY',MN(ln,'MULTIPLY',MN(ln,'SINE',MN(ln,'MULTIPLY',rr,420)),.12),MN(ln,'LESS_THAN',rr,.5))
    serit=MN(ln,'MULTIPLY',MN(ln,'MULTIPLY',MN(ln,'GREATER_THAN',rr,.385),MN(ln,'LESS_THAN',rr,.452)),MN(ln,'GREATER_THAN',MN(ln,'ABSOLUTE',lsx.outputs[1]),.1))   # beyaz yanak şeridi
    lmx=ln.nodes.new('ShaderNodeMixRGB');ln.links.new(serit,lmx.inputs[0]);lmx.inputs[1].default_value=(.014,.014,.015,1);lmx.inputs[2].default_value=(.82,.82,.8,1);ln.links.new(lmx.outputs[0],lp.inputs['Base Color'])
    kab=MN(ln,'MULTIPLY',kab,MN(ln,'SUBTRACT',1,serit))
    lbp=ln.nodes.new('ShaderNodeBump');lbp.inputs['Strength'].default_value=.9;lbp.inputs['Distance'].default_value=.012;ln.links.new(MN(ln,'SUBTRACT',kab,oluk),lbp.inputs['Height']);ln.links.new(lbp.outputs[0],lp.inputs['Normal'])
    krom=bpy.data.materials.new('krom');krom.use_nodes=True;kp=krom.node_tree.nodes['Principled BSDF'];kp.inputs['Base Color'].default_value=(.86,.87,.9,1);kp.inputs['Metallic'].default_value=1;kp.inputs['Roughness'].default_value=.055
    kauc=bpy.data.materials.new('kaucuk');kauc.use_nodes=True;kq=kauc.node_tree.nodes['Principled BSDF'];kq.inputs['Base Color'].default_value=(.012,.012,.013,1);kq.inputs['Roughness'].default_value=.6
    def lathe(name,prof,seg,mat,par,s=1):
        vs=[];fs=[];n=len(prof)
        for k in range(seg):
            a=2*math.pi*k/seg
            for y,r in prof:vs.append((r*math.cos(a),s*y,r*math.sin(a)))
        for k in range(seg):
            for i in range(n-1):fs.append((k*n+i,k*n+i+1,((k+1)%seg)*n+i+1,((k+1)%seg)*n+i))
        me=bpy.data.meshes.new(name);me.from_pydata(vs,[],fs);b=bmesh.new();b.from_mesh(me);bmesh.ops.recalc_face_normals(b,faces=b.faces);b.to_mesh(me);b.free()
        for p in me.polygons:p.use_smooth=True
        me.materials.append(mat);return obj(name,me,par)
    LAS=[(-.150,.286),(-.157,.33),(-.160,.41),(-.154,.47),(-.138,.505),(-.112,.521),(-.07,.525),(0,.525),(.07,.525),(.112,.521),(.138,.505),(.154,.47),(.160,.41),(.157,.33),(.150,.286)]
    JANT=[(.150,.290),(.163,.297),(.171,.289),(.174,.276),(.170,.262),(.158,.246),(.150,.225),(.146,.200),(.146,.150),(.152,.138),(.176,.128),(.198,.108),(.21,.075),(.216,.035),(.217,.001)]   # tam krom kapak
    DISK=[(.066,.246),(.060,.2),(.062,.118)]                                                            # parlak siyah iç yüz
    GOBEK=[(.062,.122),(.082,.118),(.150,.108),(.176,.092),(.19,.055),(.196,.022),(.197,.001)]          # krom göbek kapağı
    pj=bpy.data.materials.new('piyano');pj.use_nodes=True;pq=pj.node_tree.nodes['Principled BSDF'];pq.inputs['Base Color'].default_value=(.006,.006,.008,1);pq.inputs['Roughness'].default_value=.08;pq.inputs['Coat Weight'].default_value=1
    KAN={}
    for s_ in(-1,1):                                                                                   # türbin kanadı (instancing için tek mesh)
        bmk=bmesh.new();pts=[]
        for rr_,hw,ya,yb,sw in((.112,.018,.064,.094,0),(.19,.03,.07,.112,.014),(.262,.04,.082,.128,.04)):
            for dy,dz in((ya,-hw),(ya,hw),(yb,hw*.55),(yb,-hw*.55)):pts.append(bmk.verts.new((rr_,s_*dy,dz+sw)))
        for k in range(2):
            for j in range(4):bmk.faces.new((pts[k*4+j],pts[k*4+(j+1)%4],pts[k*4+4+(j+1)%4],pts[k*4+4+j]))
        bmk.faces.new(pts[0:4]);bmk.faces.new(pts[8:12][::-1]);bmesh.ops.recalc_face_normals(bmk,faces=bmk.faces);bmesh.ops.bevel(bmk,geom=bmk.edges[:],offset=.004,segments=2,affect='EDGES',profile=.5)
        km=bpy.data.meshes.new('kanat');bmk.to_mesh(km);bmk.free();km.materials.append(krom)
        for p in km.polygons:p.use_smooth=True
        KAN[s_]=km
    ICJ=[(-.150,.286),(-.12,.27),(-.06,.2),(-.05,.001)]
    bpy.ops.mesh.primitive_uv_sphere_add(radius=.015,segments=14,ring_count=8);bj=bpy.context.object;bj.scale=(1,1.5,1);bpy.ops.object.transform_apply(scale=True);[setattr(p,'use_smooth',True) for p in bj.data.polygons];BIJ=bj.data;BIJ.materials.append(krom);bpy.data.objects.remove(bj)
    bpy.ops.mesh.primitive_cylinder_add(radius=.017,depth=.014,vertices=20,rotation=(math.pi/2,0,0));dj=bpy.context.object;bpy.ops.object.transform_apply(rotation=True);dj.scale=(.75,1,1.7);bpy.ops.object.transform_apply(scale=True);DEL=dj.data;DEL.materials.append(kauc);bpy.data.objects.remove(dj)
    wheels=[]
    for wi,(wx,wr_) in enumerate(WX):
        for s in(-1,1):
            # davlumbaz kesici (D biçimli prizma)
            n=28;rc=.6;prof2=[(wx+rc*math.cos(math.pi*k/n),ZW+rc*math.sin(math.pi*k/n)) for k in range(n+1)]+[(wx-rc,-.2),(wx+rc,-.2)];prof2=prof2[:n+1]+[(wx-rc,-.2),(wx+rc,-.2)]
            y0,y1=s*(W/2-.5),s*(W/2+.1);cv=[(x,y0,z) for x,z in prof2]+[(x,y1,z) for x,z in prof2];k=len(prof2);cf=[tuple(range(k)),tuple(range(2*k-1,k-1,-1))]+[(i,(i+1)%k,k+(i+1)%k,k+i) for i in range(k)]
            cm=bpy.data.meshes.new('kes');cm.from_pydata(cv,[],cf);b2=bmesh.new();b2.from_mesh(cm);bmesh.ops.recalc_face_normals(b2,faces=b2.faces);b2.to_mesh(cm);b2.free();cm.materials.append(kara);co=obj('kes',cm,govde);co.hide_render=True;co.display_type='WIRE'
            md=body.modifiers.new('dav','BOOLEAN');md.operation='DIFFERENCE';md.object=co;md.solver='EXACT'
            try:md.material_mode='TRANSFER'
            except Exception as e:print('matmode',e)
            # tekerlek
            wo=obj('teker',None,root);wo.location=(wx,s*(W/2-.19),ZW);wo.rotation_mode='XYZ'
            lathe('lastik',LAS,64,las,wo);lathe('jant',JANT,64,krom,wo,s);lathe('icjant',ICJ,24,kauc,wo,s)
            for k2 in range(10):                                   # bijonlar ve el delikleri: instancing (ortak mesh)
                a=2*math.pi*k2/10;b1=obj('bijon',BIJ,wo);b1.location=(.175*math.cos(a),s*.152,.175*math.sin(a))     # bijon kapakları
                a+=math.pi/10;d1=obj('delik',DEL,wo);d1.location=(.226*math.cos(a),s*.1505,.226*math.sin(a));d1.rotation_euler=(0,-a,0)
            # davlumbaz fitili
            cu=bpy.data.curves.new('fitil','CURVE');cu.dimensions='3D';cu.bevel_depth=.022;cu.bevel_resolution=3;sp3=cu.splines.new('POLY');sp3.points.add(32)
            for k2,pt in enumerate(sp3.points):
                a=math.pi*(k2-2)/28 if 2<=k2<=30 else (0 if k2<2 else math.pi);zz=ZW+.6*math.sin(a) if 2<=k2<=30 else (ZB+.02 if k2 in(0,32) else ZW-.1);pt.co=(wx+.6*math.cos(a),s*(W/2+.004),zz,1)
            cu.materials.append(kauc);obj('fitil',cu,govde)
            wheels.append((wo,wx,s))
    # ---------- aynalar, klima ----------
    sari=bpy.data.materials.new('sari');sari.use_nodes=True;sp_=sari.node_tree.nodes['Principled BSDF'];sp_.inputs['Base Color'].default_value=(*M['sari'],1);sp_.inputs['Roughness'].default_value=.25;sp_.inputs['Coat Weight'].default_value=.6
    ikaz=bpy.data.materials.new('ikaz');ikaz.use_nodes=True;iq=ikaz.node_tree.nodes['Principled BSDF'];iq.inputs['Base Color'].default_value=(1,.35,.02,1);iq.inputs['Emission Color'].default_value=(1,.32,.02,1);iq.inputs['Emission Strength'].default_value=9
    siy=bpy.data.materials.new('siyah');siy.use_nodes=True;sy=siy.node_tree.nodes['Principled BSDF'];sy.inputs['Base Color'].default_value=(.01,.01,.012,1);sy.inputs['Roughness'].default_value=.12
    def rbox(a,b,mat,bev=.04,par=govde):
        bpy.ops.mesh.primitive_cube_add(size=1);o=bpy.context.object;o.scale=[b[i]-a[i] for i in range(3)];o.location=[(a[i]+b[i])/2 for i in range(3)];bpy.ops.object.transform_apply(location=False,scale=True);d=o.modifiers.new('b','BEVEL');d.width=bev;d.segments=4
        for p in o.data.polygons:p.use_smooth=True
        o.data.materials.append(mat);o.parent=par;return o
    ayn=bpy.data.materials.new('ayna');ayn.use_nodes=True;ap=ayn.node_tree.nodes['Principled BSDF'];ap.inputs['Base Color'].default_value=(.8,.82,.85,1);ap.inputs['Metallic'].default_value=1;ap.inputs['Roughness'].default_value=.02
    def elips(c,sc_,mat,par=govde):
        bpy.ops.mesh.primitive_uv_sphere_add(segments=28,ring_count=16,radius=1,location=c);o=bpy.context.object;o.scale=sc_;bpy.ops.object.transform_apply(location=False,scale=True)
        for p in o.data.polygons:p.use_smooth=True
        o.data.materials.append(mat);o.parent=par;return o
    for s in(-1,1):
        # ayna kolu: yassı kanat kesitli, köşeden çıkıp aşağı kıvrılan kol (boru değil)
        from mathutils import Vector as _V
        cp=[_V(p) for p in((4.55,s*1.10,3.05),(4.95,s*1.24,3.10),(5.32,s*1.40,3.06),(5.56,s*1.485,2.92),(5.625,s*1.5,2.74),(5.63,s*1.5,2.56))];cp=[cp[0]]+cp+[cp[-1]];sm=[]
        for i in range(1,len(cp)-2):
            for k in range(8):
                t=k/8;p0,p1,p2,p3=cp[i-1],cp[i],cp[i+1],cp[i+2];sm.append(.5*((2*p1)+(-p0+p2)*t+(2*p0-5*p1+4*p2-p3)*t*t+(-p0+3*p1-3*p2+p3)*t**3))
        sm.append(cp[-2]);Bn=_V((-.45,s*.89,0)).normalized();vs=[];fs=[];NS=14
        for i,p in enumerate(sm):
            tg=(sm[min(i+1,len(sm)-1)]-sm[max(i-1,0)]).normalized();wd=tg.cross(Bn).normalized();u=i/(len(sm)-1);ha=.085-.03*u;hb=.024-.006*u
            for j in range(NS):
                q=2*math.pi*j/NS;vs.append(tuple(p+wd*ha*math.cos(q)+Bn*hb*math.sin(q)))
        for i in range(len(sm)-1):
            for j in range(NS):fs.append((i*NS+j,i*NS+(j+1)%NS,(i+1)*NS+(j+1)%NS,(i+1)*NS+j))
        km=bpy.data.meshes.new('aynakol');km.from_pydata(vs,[],fs)
        for p in km.polygons:p.use_smooth=True
        km.materials.append(siy);obj('aynakol',km,govde)
        rbox((5.585,s*1.5-.1,2.14),(5.655,s*1.5+.1,2.63),siy,.034);rbox((5.625,s*1.5-.094,2.15),(5.7,s*1.5+.094,2.62),sari,.045)      # siyah çerçeve + gövde rengi kapak
        rbox((5.576,s*1.5-.08,2.30),(5.589,s*1.5+.08,2.60),ayn,.005);rbox((5.576,s*1.5-.08,2.165),(5.589,s*1.5+.08,2.285),ayn,.005)   # ana cam + geniş açı
        for xm,zm in((-4.32,.665),(-2.89,.665),(-1.2,.665),(1.0,.665),(3.97,.895)):                    # yan ikaz lambaları
            o=rbox((xm-.05,s*(W/2-.012)-.012,zm-.016),(xm+.05,s*(W/2-.012)+.012,zm+.016),ikaz,.006)
    _pm={}
    def pacm(f):                                                                                         # yazılı lastik paçalık (krom harf + krom ağırlık)
        if not os.path.exists(D+f):return kauc
        if f in _pm:return _pm[f]
        m_=bpy.data.materials.new(f);m_.use_nodes=True;n_=m_.node_tree;q=n_.nodes['Principled BSDF'];c_=n_.nodes.new('ShaderNodeTexCoord');s_=n_.nodes.new('ShaderNodeSeparateXYZ');n_.links.new(c_.outputs['Generated'],s_.inputs[0])
        v_=n_.nodes.new('ShaderNodeCombineXYZ');n_.links.new(MN(n_,'SUBTRACT',1,s_.outputs[1]),v_.inputs[0]);n_.links.new(s_.outputs[2],v_.inputs[1]);t_=n_.nodes.new('ShaderNodeTexImage');t_.image=bpy.data.images.load(D+f);t_.extension='EXTEND';n_.links.new(v_.outputs[0],t_.inputs[0])
        n_.links.new(t_.outputs[0],q.inputs['Base Color']);w_=n_.nodes.new('ShaderNodeRGBToBW');n_.links.new(t_.outputs[0],w_.inputs[0]);g_=MN(n_,'GREATER_THAN',w_.outputs[0],.6);n_.links.new(g_,q.inputs['Metallic']);n_.links.new(MN(n_,'SUBTRACT',.6,MN(n_,'MULTIPLY',g_,.48)),q.inputs['Roughness'])
        _pm[f]=m_;return m_
    for wx_,_ in WX:                                                                                     # çamurluklar
        for s in(-1,1):rbox((wx_-.66,s*(W/2-.255)-.215,.12),(wx_-.635,s*(W/2-.255)+.215,.64),pacm('pacalik.png'),.004)
    if os.path.exists(D+'etek.png'):rbox((-L/2+.27,-1.16,.13),(-L/2+.295,1.16,.42),pacm('etek.png'),.004)                 # arka boy paçalık
    o=rbox((-3.6,-.98,ZR-.08),(2.9,.98,ZR+.15),sari,.1);rbox((-1.5,-.82,ZR+.05),(1.3,.82,ZR+.2),sari,.08);rbox((-1.2,-.6,ZR+.19),(1.0,.6,ZR+.215),kara,.01)
    rbox((3.3,-.45,ZR-.03),(4.2,.45,ZR+.035),sari,.03);rbox((-5.0,-.45,ZR-.03),(-4.1,.45,ZR+.035),sari,.03)       # tavan kapakları
    bpy.ops.mesh.primitive_cylinder_add(radius=.007,depth=.55,vertices=8,location=(4.55,.5,ZR+.27));an=bpy.context.object;an.data.materials.append(siy);an.parent=govde
    bpy.ops.mesh.primitive_cylinder_add(radius=.045,depth=.3,vertices=16,location=(-5.45,-.75,.3),rotation=(0,math.pi/2,0));ez=bpy.context.object;ez.data.materials.append(krom);ez.parent=govde   # egzoz
    rbox((-5.2,-1.05,.24),(4.5,1.05,.5),kara,.02)                                                     # alt şasi
    # ---------- IK süspansiyon ----------
    ad_=bpy.data.armatures.new('suspansiyon');arm=obj('suspansiyon',ad_,govde);bpy.context.view_layer.objects.active=arm;bpy.ops.object.mode_set(mode='EDIT')
    for i,(wo,wx,s) in enumerate(wheels):
        y=s*(W/2-.19);a=ad_.edit_bones.new('ust%d'%i);a.head=(wx-.75,y,.98);a.tail=(wx-.42,y,.62);b=ad_.edit_bones.new('alt%d'%i);b.head=a.tail;b.tail=(wx,y,ZW);b.parent=a;b.use_connect=True
    bpy.ops.object.mode_set(mode='POSE');hedef=[]
    for i,(wo,wx,s) in enumerate(wheels):
        h=obj('ik_hedef',None,root);h.location=(wx,s*(W/2-.19),ZW);hedef.append(h)
        c=arm.pose.bones['alt%d'%i].constraints.new('IK');c.target=h;c.chain_count=2;c.use_stretch=True
        cl=wo.constraints.new('COPY_LOCATION');cl.target=arm;cl.subtarget='alt%d'%i;cl.head_tail=1.0
    bpy.ops.object.mode_set(mode='OBJECT')
    # ---------- hareket (N karede döngü): gövde yaylanır, tekerlekler IK ile yolda kalır ----------
    govde.rotation_mode='XYZ'
    for f in range(-2,FMAX or N+3):
        a=2*math.pi*f/N;govde.location=(0,0,-BAS+.011*math.sin(2*a)+.005*math.sin(5*a+1));govde.rotation_euler=(.006*math.sin(a+.5)+.003*math.sin(3*a),.0035*math.sin(2*a+2),0)
        govde.keyframe_insert('location',frame=f);govde.keyframe_insert('rotation_euler',frame=f)
        for i,h in enumerate(hedef):h.location.z=ZW+.006*max(0,math.sin(3*a+i*1.3))**3;h.keyframe_insert('location',frame=f)
    for wo,wx,s in wheels:
        for f,an in((0,0),(N,rad)):wo.rotation_euler=(0,an,0);wo.keyframe_insert('rotation_euler',frame=f)
    # farlar
    for yy in(-.85,.85):
        l=bpy.data.lights.new('f','SPOT');l.energy=12000;l.spot_size=.8;l.spot_blend=.6;l.color=(1,.93,.82);o=obj('f',l,govde);o.location=(5.95,yy,.9);o.rotation_euler=(0,math.radians(-85),0)
    return root,wheels,dict(L=L,HH=HH,W=W,ZR=ZR)
def lin_all():
    for ob in bpy.data.objects:
        ad=ob.animation_data
        if not ad or not ad.action or not ob.name.startswith(('teker','dunya')):continue
        a=ad.action
        try:fcs=list(a.fcurves)
        except AttributeError:fcs=[fc for l in a.layers for s in l.strips for cb in s.channelbags for fc in cb.fcurves]
        for fc in fcs:
            fc.extrapolation='LINEAR'
            for kp in fc.keyframe_points:kp.interpolation='LINEAR'
