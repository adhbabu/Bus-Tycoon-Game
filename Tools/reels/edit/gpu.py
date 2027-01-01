# Ekran kartı varsa Cycles'ı ona alır (OptiX > CUDA), yoksa işlemcide kalır.
import bpy,sys
def arg():
    return sys.argv[sys.argv.index('--')+1:] if '--' in sys.argv else sys.argv[1:]
def ac(sc):
    try:
        p=bpy.context.preferences.addons['cycles'].preferences
        for t in('OPTIX','CUDA'):
            try:
                p.compute_device_type=t
                (getattr(p,'refresh_devices',None) or p.get_devices)()
                ds=[d for d in p.devices if d.type==t]
                if ds:
                    for d in p.devices:d.use=(d.type==t)
                    sc.cycles.device='GPU'
                    try:sc.cycles.denoiser='OPTIX' if t=='OPTIX' else 'OPENIMAGEDENOISE'
                    except Exception as e:print('denoiser',e)
                    print('GPU:',t,[d.name for d in ds]);return t
            except Exception as e:print('gpu dene',t,e)
    except Exception as e:print('gpu yok',e)
    sc.cycles.device='CPU';print('GPU: yok, CPU');return 'CPU'
