# Gün 1 girişi (Blender, pip: bpy). Kullanım: python sahne.py 0-74 720 1280 16 KLASOR ; ardından: python isle.py KLASOR -> kare/ ; sonra render.js --giris kare/
import bpy,math,random,sys
from mathutils import Vector
args=sys.argv[1:];frames=[int(x) for x in args[0].split(',')] if ',' in args[0] or args[0].isdigit() else list(range(int(args[0].split('-')[0]),int(args[0].split('-')[1])+1))
W,H,SPP=int(args[1]),int(args[2]),int(args[3]);OUT=args[4]
bpy.ops.wm.read_factory_settings(use_empty=True);sc=bpy.context.scene;FPS=30
F,S,HZ=1.43,9.13,.60
def iz(u):
    a=1-(.516-u)/(.516-.089)*.53;b=1-(u-.516)/(.88-.516)*.142
    k=26;m=-math.log(math.exp(-k*a)+math.exp(-k*b))/k+.012   # yumuşak köşe
    return max(.36,m)
def P(u,v):z=1/iz(u);return Vector(((u-.5)*z/F*S,z*S,-(v-HZ)*z/F*S))
AX=Vector((.483,-.876,0)).normalized();SIDE=Vector((AX.y,-AX.x,0)) # AX: gidiş yönü; SIDE: kameraya bakan yan
if SIDE.y>0:SIDE=-SIDE
GZ=-1.45
def emi(name,col,s=1,img=None):
    m=bpy.data.materials.new(name);m.use_nodes=True;n=m.node_tree;n.nodes.clear();o=n.nodes.new('ShaderNodeOutputMaterial');e=n.nodes.new('ShaderNodeEmission');e.inputs[1].default_value=s
    if img:
        t=n.nodes.new('ShaderNodeTexImage');t.image=bpy.data.images.load(img);t.extension='CLIP';n.links.new(t.outputs[0],e.inputs[0]);tr=n.nodes.new('ShaderNodeBsdfTransparent');mx=n.nodes.new('ShaderNodeMixShader')
        n.links.new(t.outputs[1],mx.inputs[0]);n.links.new(tr.outputs[0],mx.inputs[1]);n.links.new(e.outputs[0],mx.inputs[2]);n.links.new(mx.outputs[0],o.inputs[0])
    else:e.inputs[0].default_value=(*col,1);n.links.new(e.outputs[0],o.inputs[0])
    return m
def mesh(name,v,f,mat,uv=None):
    m=bpy.data.meshes.new(name);m.from_pydata(v,[],f);o=bpy.data.objects.new(name,m);sc.collection.objects.link(o);m.materials.append(mat)
    if uv:
        l=m.uv_layers.new()
        for lp in m.loops:l.data[lp.index].uv=uv[lp.vertex_index]
    return o
import os;D=os.path.dirname(os.path.abspath(__file__))+'/'
# otobüs: logodaki çizim, gerçek derinlikli yüzeye giydirilmiş
N=320;v=[];uv=[];f=[]
for i in range(N+1):
    u=i/N
    for w in(0,1):v.append(P(u,.2+.62*w));uv.append((u,1-(.2+.62*w)))
for i in range(N):f.append((2*i,2*i+1,2*i+3,2*i+2))
bus=mesh('bus',v,f,emi('b',None,1,D+'bus.png'),uv)
root=bpy.data.objects.new('kok',None);sc.collection.objects.link(root);bus.parent=root
wheels=[]
for(cx,cy,ry,im)in((364/1024,732/1024,50/1024,'j1.png'),(149/1024,695/1024,33/1024,'j2.png')):
    c=P(cx,cy)+SIDE*.02;r=ry/iz(cx)/F*S;up=Vector((0,0,1));n=48
    vs=[Vector((0,0,0))]+[AX*math.cos(a)*r+up*math.sin(a)*r for a in[2*math.pi*k/n for k in range(n)]]
    uvs=[(.5,.5)]+[(.5+.5*math.cos(2*math.pi*k/n),.5+.5*math.sin(2*math.pi*k/n)) for k in range(n)]
    o=mesh('j',vs,[(0,1+k,1+(k+1)%n) for k in range(n)],emi('j',None,1,D+im),uvs);o.location=c;o.parent=root;o.rotation_mode='AXIS_ANGLE';wheels.append((o,r*1.5))
# yol
m=bpy.data.materials.new('yol');m.use_nodes=True;p=m.node_tree.nodes['Principled BSDF'];p.inputs['Base Color'].default_value=(.006,.012,.028,1);p.inputs['Roughness'].default_value=.23
mesh('yol',[(-80,-10,GZ),(80,-10,GZ),(80,160,GZ),(-80,160,GZ)],[(0,1,2,3)],m)
# hat çizgileri: yolda düz gelir, arkada logodaki gibi kıvrılıp yükselir
base=P(.385,.79);base.z=GZ
def path(s,off):
    b=max(0,-s-10);a=min(b/17,2.35)
    R=17
    q=base+AX*max(s,-10)
    if b>0:
        L=min(b,2.35*R);a=L/R;fw=-AX;rt=Vector((.876,.483,0))
        q=q+fw*(R*math.sin(a))+rt*(R*(1-math.cos(a)));d=(fw*math.cos(a)+rt*math.sin(a));
        if b>L:q=q+d*(b-L)
        nrm=Vector((d.y,-d.x,0))*-1;q.z+=5.2*(a/2.35)**2
        side=nrm if nrm.dot(SIDE)>0 or a>.1 else SIDE
        side=(SIDE*math.cos(a)+AX*-math.sin(a)*(1))
    else:side=SIDE
    return q+side*off,side
cols=[((1,.54,.045),.75),((1,.075,.06),1.45),((.0,.62,.52),2.15)]
dots=[];dm=emi('d',(1,1,1),1.6)
for c,(col,off) in enumerate(cols):
    vs=[];fs=[];ss=[14-.35*k for k in range(230)]
    for s in ss:
        q,sd=path(s,off)
        for w in(-.2,.2):vs.append(q+sd*w+Vector((0,0,.02)))
    for k in range(len(ss)-1):fs.append((2*k,2*k+1,2*k+3,2*k+2))
    mesh('hat',vs,fs,emi('h%d'%c,col,1.0))
    for k in range(14):
        bpy.ops.mesh.primitive_cylinder_add(radius=.27,depth=.02,vertices=32);o=bpy.context.object;o.data.materials.append(dm);dots.append((o,off,k*5.2+c*1.5))
# uzakta şehir ışıkları
random.seed(4);lm=[emi('l%d'%i,c,6) for i,c in enumerate(((1,.6,.25),(1,.8,.5),(.35,.6,1)))]
for k in range(110):
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=1,radius=random.uniform(.05,.16),location=(random.uniform(-45,45),random.uniform(55,90),GZ+random.random()**2*7+.2));bpy.context.object.data.materials.append(random.choice(lm))
# farlar yolu aydınlatır
for(u,vv)in((585/1024,672/1024),(880/1024,672/1024)):
    l=bpy.data.lights.new('far','SPOT');l.energy=900;l.spot_size=1.1;l.spot_blend=.8;l.color=(.85,.93,1);o=bpy.data.objects.new('far',l);sc.collection.objects.link(o);o.parent=root;o.location=P(u,vv)+AX*.25;o.rotation_euler=(AX+Vector((0,0,-.22))).to_track_quat('-Z','Y').to_euler()
w=bpy.data.worlds.new('w');sc.world=w;w.use_nodes=True;w.node_tree.nodes['Background'].inputs[0].default_value=(.0030,.0091,.0296,1);w.node_tree.nodes['Background'].inputs[1].default_value=1
cam=bpy.data.cameras.new('c');co=bpy.data.objects.new('c',cam);sc.collection.objects.link(co);sc.camera=co;cam.sensor_fit='HORIZONTAL';cam.sensor_width=36;cam.lens=36*F
# kadraj: ufuk çizgisi ekranın %61'inde
cam.shift_y=(.61-.5)*H/W
def sm(a,b,t):t=min(1,max(0,(t-a)/(b-a)));return t*t*(3-2*t)
END=2.5
def busS(t): # otobüsün kendi ekseni boyunca konumu (m); 0 = logodaki duruş
    a=1-min(1,t/1.25);return -7.5*a**3+ .55*max(0,t-1.0) + 26*max(0,t-1.9)**2
for fr in range(-1,int(END*FPS)+2):
    t=fr/FPS;s=busS(t)
    root.location=AX*s+Vector((0,0,.018*math.sin(t*31)));root.keyframe_insert('location',frame=fr)
    trav=15*t+s
    for o,r in wheels:o.rotation_axis_angle=(trav/r*1.0,*(-SIDE));o.keyframe_insert('rotation_axis_angle',frame=fr)
    for o,off,ph in dots:
        x=13.5-((ph+15*t)%72.8);q,_=path(x,off);o.location=q+Vector((0,0,.04));o.keyframe_insert('location',frame=fr)
    # kamera yay çizer
    a=math.radians(15*(1-sm(0,1.9,t))-5);piv=Vector((.1,9.6,0));c=Vector((0,0,.75*(1-sm(0,1.7,t))));d=c-piv;d.rotate(__import__('mathutils').Euler((0,0,a)))
    co.location=piv+d;co.rotation_euler=(math.radians(90),math.radians(-4*(1-sm(0,1.6,t))),a);co.keyframe_insert('location',frame=fr);co.keyframe_insert('rotation_euler',frame=fr)
r=sc.render;r.engine='CYCLES';r.resolution_x,r.resolution_y=W,H;r.fps=FPS;r.use_motion_blur=True;r.motion_blur_shutter=.4;r.use_persistent_data=True
c=sc.cycles;c.device='CPU';c.samples=SPP;c.use_denoising=True;c.max_bounces=3;c.transparent_max_bounces=8;c.use_adaptive_sampling=False
sc.view_settings.view_transform='Standard';r.image_settings.file_format='PNG'
for fr in frames:
    sc.frame_set(fr);r.filepath=f'{OUT}/k{fr:03d}.png';bpy.ops.render.render(write_still=True)
