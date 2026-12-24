# 从零做的“坐在桌前喝一口咖啡”。用法：blender -b --python sip.py -- <输出前缀> <帧列表|all> <视角列表> <宽> <高>
import bpy, sys, math
from mathutils import Vector as V, Matrix as Mx, Quaternion as Q
A=sys.argv[sys.argv.index('--')+1:]
FPS=30; DUR=8.6; N=int(FPS*DUR)
bpy.ops.wm.read_homefile(use_empty=True)
bpy.ops.import_scene.vrm(filepath='D:/AIClaude/ai_girlfriend_vrm/assets/models/senpai.vrm')
sc=bpy.context.scene; arm=[o for o in sc.objects if o.type=='ARMATURE'][0]; pb=arm.pose.bones
meshes=[o for o in sc.objects if o.type=='MESH']; face=next(o for o in meshes if o.name.startswith('Face')); body=next(o for o in meshes if o.name.startswith('Body'))
bpy.context.view_layer.objects.active=arm; bpy.ops.object.mode_set(mode='EDIT')
for e in arm.data.edit_bones:
    if e.name=='J_Bip_C_Hips': e.use_connect=False
bpy.ops.object.mode_set(mode='OBJECT'); pb=arm.pose.bones
for b in pb: b.rotation_mode='QUATERNION'
REST={b.name:b.matrix_local.copy() for b in arm.data.bones}
B=lambda s:'J_Bip_'+s
# ---------- 缓动 ----------
mj=lambda x:0 if x<=0 else 1 if x>=1 else x*x*x*(10-15*x+6*x*x)
def track(t,keys):
    'keys=[(时间,值)]：相邻两个关键姿势之间用最小急动度过渡；值相同就是停住'
    if t<=keys[0][0]: return keys[0][1]
    for (a,va),(b,vb) in zip(keys,keys[1:]):
        if t<=b:
            k=mj((t-a)/(b-a)); return va.lerp(vb,k) if isinstance(va,V) else va+(vb-va)*k
    return keys[-1][1]
def bez(t,keys):
    '手的路线：keys=[(时间,位置)]，用 Catmull-Rom 过中间点（走弧线、不在中间点停），首尾停'
    if t<=keys[0][0]: return keys[0][1].copy()
    if t>=keys[-1][0]: return keys[-1][1].copy()
    k=mj((t-keys[0][0])/(keys[-1][0]-keys[0][0])); tt=keys[0][0]+k*(keys[-1][0]-keys[0][0])
    for i in range(len(keys)-1):
        if tt<=keys[i+1][0]:
            p1,p2=keys[i][1],keys[i+1][1]; p0=keys[i-1][1] if i else p1; p3=keys[i+2][1] if i+2<len(keys) else p2
            u=(tt-keys[i][0])/(keys[i+1][0]-keys[i][0])
            return .5*((2*p1)+(p2-p0)*u+(2*p0-5*p1+4*p2-p3)*u*u+(3*p1-p0-3*p2+p3)*u**3)
def osc(t,*c): return sum(a*math.sin(2*math.pi*(n*t/DUR)+p) for a,n,p in c)   # n 为整数，首尾相接
X,Y,Z=V((1,0,0)),V((0,1,0)),V((0,0,1))
def rot(name,*r):
    'r=(轴,角度)...：按人物的左右/前后/上下轴转'
    q=Q()
    for ax,d in r: q=Q(ax,math.radians(d))@q
    m=REST[name].to_quaternion(); pb[name].rotation_quaternion=m.inverted()@q@m
def basis(a,b):
    a=a.normalized(); b=(b-a*b.dot(a)).normalized(); c=a.cross(b); return Mx((a,b,c)).transposed()
def setworld(name,R3,pos=None):
    m=(R3@REST[name].to_3x3()).to_4x4(); m.translation=pos if pos else pb[name].head; pb[name].matrix=m
upd=lambda:bpy.context.view_layer.update()
# ---------- 场景 ----------
SEAT=.352; DESK=.700; CUP0=V((-.105,-.395,DESK)); CH=.112; CR=.034
def mat(n,c,r=.6):
    m=bpy.data.materials.new(n); m.use_nodes=True; p=next(n for n in m.node_tree.nodes if n.type=='BSDF_PRINCIPLED'); next(i for i in p.inputs if i.identifier=='Base Color').default_value=(*c,1); next(i for i in p.inputs if i.identifier=='Roughness').default_value=r; return m
def box(n,c,s,m):
    bpy.ops.mesh.primitive_cube_add(size=1,location=c); o=bpy.context.object; o.name=n; o.scale=s; o.data.materials.append(m); return o
wood=mat('wood',(.55,.36,.22)); cloth=mat('c',(.72,.70,.66)); white=mat('w',(.93,.91,.87)); brown=mat('b',(.30,.17,.10)); 
box('desk',(0,-.50,DESK-.0125),(1.1,.60,.025),wood); box('seat',(0,.02,.425),(.42,.42,.05),cloth); box('back',(0,.235,.75),(.40,.03,.40),cloth)
box('paper',(.10,-.40,DESK+.002),(.21,.28,.004),white)
def cone(n,r1,r2,h,z,m):
    bpy.ops.mesh.primitive_cone_add(vertices=40,radius1=r1,radius2=r2,depth=h,location=(0,0,z)); o=bpy.context.object; o.name=n; o.data.materials.append(m); bpy.ops.object.shade_smooth_by_angle(); return o
cup=bpy.data.objects.new('cup',None); sc.collection.objects.link(cup); cup.rotation_mode='QUATERNION'
for o in (cone('cupb',.027,CR,CH-.012,(CH-.012)/2,white),cone('sleeve',.0300,.0338,.045,.050,brown),cone('lid',.0365,.034,.012,CH-.006,brown)): o.parent=cup
# ---------- 嘴的位置（静止姿势，挂在头骨上） ----------
me=face.data; mi=[i for i,m in enumerate(me.materials) if 'FaceMouth' in m.name][0]; sk=[i for i,m in enumerate(me.materials) if 'Face_00_SKIN' in m.name][0]
W_=face.matrix_world; mv=[W_@me.vertices[v].co for p in me.polygons if p.material_index==mi for v in p.vertices]
mz=sum(v.z for v in mv)/len(mv); sv=[W_@me.vertices[v].co for p in me.polygons if p.material_index==sk for v in p.vertices]
MOUTH=min((v for v in sv if abs(v.x)<.008 and abs(v.z-mz)<.02),key=lambda v:abs(v.z-mz)*1.0+v.y).copy(); print('MOUTH',tuple(round(c,3) for c in MOUTH))
# ---------- 手指 ----------
AX=(.078,.044); GH=.060      # 杯子中轴在手掌坐标里的位置（沿手指、朝掌心）、握在杯子多高的地方
def solve():
    '每节手指弯到刚好贴着杯壁'
    out={}; h=arm.data.bones[B('R_Hand')].head_local
    for f in ('Index','Middle','Ring','Little'):
        bs=[arm.data.bones[B(f'R_{f}{j}')] for j in (1,2,3)]; p=bs[0].head_local-h; x,y=-p.x,-p.z; up=-p.y; r=.027+.007*(GH+up)/CH+.0085; a=0; an=[]
        for b in bs:
            L=b.length; lo,hi=a-10,a+95
            for _ in range(30):
                m=(lo+hi)/2; k=math.radians(m); d=min(math.hypot(x+L*u*math.cos(k)-AX[0],y+L*u*math.sin(k)-AX[1]) for u in (.6,1))
                lo,hi=(m,hi) if d>r else (lo,m)
            k=math.radians(lo); x+=L*math.cos(k); y+=L*math.sin(k); an.append(lo-a); a=lo
        out[f]=an
    return out
GRIP=solve(); print('CHECK 握杯弯曲',{k:[round(a) for a in v] for k,v in GRIP.items()})
def fingers(side,curl,spread=0,thumb=(0,0,0),g=0):
    s=-1 if side=='R' else 1
    for i,(f,k) in enumerate((('Index',.9),('Middle',1),('Ring',1.05),('Little',1.1))):
        for j,w in ((1,.8),(2,1.15),(3,.7)):
            r=[(Y,s*(curl*k*w*(1-g)+GRIP[f][j-1]*g))]
            if j==1: r.append((Z,s*spread*(1.5-i)*(1-g)))
            rot(B(f'{side}_{f}{j}'),*r)
    # 拇指：按“在手掌坐标里指向哪”来摆（x=手指方向 y=拇指侧 z=掌心朝向），再换算成各节的转动
    prev=Q()
    for n,d in zip((1,2,3),thumb):
        nm=B(f'{side}_Thumb{n}'); r0=(arm.data.bones[nm].tail_local-arm.data.bones[nm].head_local).normalized()
        d=V((s*d[0],-d[1],-d[2])).normalized(); q=r0.rotation_difference(d); l=prev.inverted()@q; prev=q
        m=REST[nm].to_quaternion(); pb[nm].rotation_quaternion=m.inverted()@l@m
# ---------- 手臂：两节 IK，手肘朝 pole ----------
L1,L2=.219,.213
def armik(side,wrist,pole,hd,palm):
    s=-1 if side=='R' else 1; u0,b0=V((s,0,0)),V((0,-1,0)); R0=basis(u0,b0)
    sh=pb[B(side+'_UpperArm')].head.copy(); d=wrist-sh; L=min(d.length,(L1+L2)*.995); d.normalize()
    ca=(L1*L1+L*L-L2*L2)/(2*L1*L); p=(pole-d*pole.dot(d)).normalized()
    el=sh+d*L1*ca+p*L1*math.sqrt(max(0,1-ca*ca)); w=sh+d*L
    u=(el-sh).normalized(); f=(w-el).normalized(); b=(f-u*f.dot(u)); h=u.cross(b).normalized()
    setworld(B(side+'_UpperArm'),basis(u,b)@R0.transposed()); upd()
    Rf=basis(f,h.cross(f))@R0.transposed()
    H0=basis(u0,V((0,0,-1))); Rh=basis(hd,palm)@H0.transposed()
    # 手相对小臂的扭转分一半给小臂，免得手腕拧成麻花
    rel=(Rf.transposed()@Rh).to_quaternion(); tw=2*math.atan2(V((rel.x,rel.y,rel.z)).dot(u0),rel.w); tw=(tw+math.pi)%(2*math.pi)-math.pi
    setworld(B(side+'_LowerArm'),Rf@Mx.Rotation(tw*.55,3,u0)); upd(); setworld(B(side+'_Hand'),Rh); upd()
    return math.degrees(tw),(wrist-sh).length
# ---------- 时间表 ----------
exec(open(A[5] if len(A)>5 else 'sip_keys.py',encoding='utf-8').read())
upd()
for o in meshes: o.hide_viewport=True
log=[]; gaps=[]; rq=[]
for i in range(N+1):
    t=i/FPS; sc.frame_set(i); info=pose(t); 
    for b in pb:
        if b.name.startswith('J_') : 
            b.keyframe_insert('rotation_quaternion',frame=i)
            if b.name==B('C_Hips'): b.keyframe_insert('location',frame=i)
    cup.keyframe_insert('location',frame=i); cup.keyframe_insert('rotation_quaternion',frame=i)
    # 手指每一节离杯壁多远（负数 = 穿进去）
    Ci=(Mx.Translation(cup.location)@cup.rotation_quaternion.to_matrix().to_4x4()).inverted(); gp_=9
    if i%2==0:
        upd()
        for f in ('Index','Middle','Ring','Little','Thumb'):
            for j in '123':
                b=pb[B(f'R_{f}{j}')]
                for u in (0,.5,1):
                    q=Ci@b.head.lerp(b.tail,u)
                    if -.002<q.z<CH+.004: gp_=min(gp_,V((q.x,q.y,0)).length-(.027+.007*q.z/CH)-.0065)
        gaps.append((round(gp_*1000),round(t,2)))
    rq.append({b.name:b.rotation_quaternion.copy() for b in pb if b.name.startswith('J_Bip')})
    log.append((t,pb[B('R_Hand')].head.copy(),*info))
for o in meshes: o.hide_viewport=False
sp=[(b[1]-a[1]).length*FPS for a,b in zip(log,log[1:])]; k=max(range(len(sp)),key=sp.__getitem__)
print('CHECK 右手最快 %.2f 米/秒 @%.2fs'%(sp[k],k/FPS),'手腕扭转 %.0f~%.0f'%(min(l[2] for l in log),max(l[2] for l in log)),'最远伸手 %.3f（上限 .432）'%max(l[3] for l in log))
bad=[g for g in gaps if g[0]<-3]; print('CHECK 穿杯(毫米,秒)',bad[:40],'共',len(bad)); print('CHECK 握住时',sorted(g[0] for g in gaps if 2<g[1]<6)[::20])
J=[]
for n in rq[0]:
    d=[math.degrees(a[n].rotation_difference(b[n]).angle) for a,b in zip(rq,rq[1:])]; d=[min(x,360-x) for x in d]
    j=[abs(y-x) for x,y in zip(d,d[1:])]; m=max(range(len(j)),key=j.__getitem__); J.append((round(j[m],1),n[6:],round(m/FPS,2),round(max(d)*FPS)))
print('CHECK 相邻帧转速突变(度/帧) 前6',sorted(J,reverse=True)[:6]); print('CHECK 首尾差(度)',round(max(min(x,360-x) for x in (math.degrees(rq[0][n].rotation_difference(rq[-1][n]).angle) for n in rq[0])),2))
# ---------- 渲染 ----------
w=bpy.data.worlds.new('w'); sc.world=w; w.use_nodes=True; bg=next((n for n in w.node_tree.nodes if n.type=='BACKGROUND'),None) or w.node_tree.nodes.new('ShaderNodeBackground'); bg.inputs[0].default_value=(.62,.66,.74,1); bg.inputs[1].default_value=.55
sc.render.engine='BLENDER_EEVEE'; sc.view_settings.view_transform='Standard'; sc.render.resolution_x=int(A[3]); sc.render.resolution_y=int(A[4])
try: sc.eevee.taa_render_samples=16
except Exception: pass
l=bpy.data.objects.new('sun',bpy.data.lights.new('sun','SUN')); l.rotation_euler=(.75,.1,.6); l.data.energy=2.6; l.data.color=(1,.95,.88); sc.collection.objects.link(l)
cam=bpy.data.objects.new('cam',bpy.data.cameras.new('cam')); sc.collection.objects.link(cam); sc.camera=cam
VIEWS={'f':((-.12,-2.0,1.20),(0,-.12,.90),55),'r':((-1.55,-.95,1.12),(-.04,-.16,.90),58),'c':((-.45,-1.25,1.12),(-.05,-.12,.95),62),'l':((1.5,-.9,1.1),(.0,-.16,.86),52),'s':((-2.6,-.35,.85),(0,-.15,.62),50)}
fr=range(N) if A[1]=='all' else [int(float(x)*FPS) for x in A[1].split(',')]
for v in A[2].split(','):
    p,tg,ln=VIEWS.get(v,VIEWS['f']); cam.location=p; cam.data.lens=ln; cam.rotation_euler=(V(tg)-V(p)).to_track_quat('-Z','Y').to_euler()
    for n,i in enumerate(fr):
        sc.frame_set(i)
        if v in 'hkm':
            tg=(cup.location+V((0,0,.055))) if v in 'hk' else pb[B('C_Head')].head+V((0,-.03,.04)); p=tg+{'h':V((-.30,-.62,.22)),'k':V((-.55,.25,.35)),'m':V((.62,-.45,.03))}[v]
            cam.location=p; cam.data.lens=70 if v!='m' else 62; cam.rotation_euler=(V(tg)-V(p)).to_track_quat('-Z','Y').to_euler()
        sc.render.filepath=f'{A[0]}_{v}_{n:04d}.png'; bpy.ops.render.render(write_still=True)
