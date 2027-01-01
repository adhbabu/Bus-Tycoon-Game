# Hız ve görüntü testi: python/blender ile otobüsü boş zeminde çizer.  blender -b -P test_otobus.py -- W H SPP
import bpy,sys,os,time
from mathutils import Vector
D=os.path.dirname(os.path.abspath(__file__))+os.sep;sys.path.insert(0,D)
import ekran;a=ekran.arg();W,H,SPP=(int(a[0]),int(a[1]),int(a[2])) if len(a)>=3 else (1080,1920,64)
bpy.ops.wm.read_factory_settings(use_empty=True);sc=bpy.context.scene
import bus3d;root,wheels,info=bus3d.build_bus(D,N=75,rad=75*.8/.525,FMAX=80);bus3d.lin_all()
bpy.ops.mesh.primitive_plane_add(size=300);g=bpy.context.object;m=bpy.data.materials.new('z');m.use_nodes=True;p=m.node_tree.nodes['Principled BSDF'];p.inputs['Base Color'].default_value=(.05,.05,.055,1);p.inputs['Roughness'].default_value=.35;g.data.materials.append(m)
w=bpy.data.worlds.new('w');sc.world=w;w.use_nodes=True;s=w.node_tree.nodes.new('ShaderNodeTexSky');s.sun_elevation=.22;s.sun_rotation=2.6;w.node_tree.links.new(s.outputs[0],w.node_tree.nodes['Background'].inputs[0]);w.node_tree.nodes['Background'].inputs[1].default_value=.16
cam=bpy.data.cameras.new('c');co=bpy.data.objects.new('c',cam);sc.collection.objects.link(co);sc.camera=co
r=sc.render;r.engine='CYCLES';r.resolution_x,r.resolution_y=W,H;sc.cycles.samples=SPP;sc.cycles.use_denoising=True;ekran.ac(sc);r.use_motion_blur=True
sc.view_settings.view_transform='AgX';sc.view_settings.look='AgX - Punchy';sc.view_settings.exposure=-1.75
os.makedirs(D+'test',exist_ok=True)
GOR=(((8.8,-4.6,2.7),(5.45,-1.4,2.6),70),((2.2,-3.3,2.3),(5.55,-1.45,2.55),70),((10.5,-2.2,2.2),(5.5,-.6,2.5),45)) if 'ayna' in a else (((9,-9,1.5),(0.5,0,1.9),30),((-9,-9,1.7),(-0.5,0,1.9),30))
for i,(p_,t_,l) in enumerate(GOR):
    co.location=p_;cam.lens=l;co.rotation_euler=(Vector(t_)-Vector(p_)).to_track_quat('-Z','Y').to_euler();sc.frame_set(5+i);t0=time.time();r.filepath=D+'test/otobus%d.png'%i;bpy.ops.render.render(write_still=True);print('SURE kare %d: %.1f sn'%(i,time.time()-t0))
