"""把一个房间烘焙成贴图：每组合并成一个网格、铺一套 UV，三种光各烘一遍，导出 GLB。

用法（Blender 后台）：blender -b --python bake.py -- <输出目录> <人物.blend> <模式,..|geo> [分辨率比例] [采样]
  geo：只导出网格和说明；模式：day / dusk / night，每个模式输出 <组>_<模式>.png（原始噪点图）
烘哪间房由环境变量 ROOM 决定（房间脚本的名字，默认 suwan）。每次都从同一份脚本重建，UV 是确定的，所以几个模式可以分开跑。
"""
import bpy, sys, os, json, time
H = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, H)
A = sys.argv[sys.argv.index('--') + 1:]; OUT, PERSON, MODES = A[0], A[1], A[2].split(','); RS = float(A[3]) if len(A) > 3 else 1; SPP = int(A[4]) if len(A) > 4 else 160; PICK = A[5].split(',') if len(A) > 5 else None      # 只重烘这几组
bpy.ops.wm.read_homefile(use_empty=True)
import importlib, kit; from kit import *
suwan = room = importlib.import_module(os.environ.get('ROOM', 'suwan')); BED_X = getattr(room, 'BED_X', .92)
sc = bpy.context.scene; sc.render.engine = 'CYCLES'; enable_gpu(); os.makedirs(OUT, exist_ok=True)
P = suwan.build(suwan.ART('sky_day')); bpy.context.view_layer.update()
SIZE = {'floor': 2048, 'wall': 2048, 'room': 2048, 'bed': 2048, 'near': 2048, 'art': 1024, 'cat': 1024, 'catd': 1024, 'curtain': 1024}
SIZE.update(getattr(room, 'SIZE', {}))

# ---- 分组 ----
new = {k: [] for k in SIZE}; glow = GROUPS['glow']; skyo = GROUPS['sky'][0]
for g, obs in GROUPS.items():
    for o in obs:
        if g == 'shell': new['floor' if o.name.startswith(('plank', 'rug')) else 'wall'].append(o)
        elif g == 'back':
            c = sum((o.matrix_world @ V(b) for b in o.bound_box), V()) / 8; new['bed' if c.x > BED_X else 'room'].append(o)
        elif g in new: new[g].append(o)
new = {g: obs for g, obs in new.items() if obs}; SIZE = {g: s for g, s in SIZE.items() if g in new}      # 没有猫的房间就没有那两组
def cull(g, me):
    """看不到的面去掉：省贴图面积"""
    bm = bmesh.new(); bm.from_mesh(me); kill = []
    for f in bm.faces:
        c = f.calc_center_median(); n = f.normal
        if g == 'floor' and n.z < .1: kill.append(f)
        elif g == 'wall' and (c.x < suwan.LEFT - .005 or c.x > suwan.RIGHT + .005 or c.y > suwan.WALL_Y + .15 or c.z > suwan.TOP + .005 or n.y > .9 and c.y > suwan.WALL_Y - .5 or c.z < .002 or c.y < -3.85): kill.append(f)
        elif g in ('room', 'bed') and ((n.y > .9 and c.y > suwan.WALL_Y - .03) or (n.z < -.9 and c.z < .03)): kill.append(f)
        elif g == 'near' and (n.z < -.9 and c.z < .45 or hasattr(suwan, 'NEAR_CULL') and suwan.NEAR_CULL(c, n)): kill.append(f)
    bmesh.ops.delete(bm, geom=kill, context='FACES'); bm.to_mesh(me); bm.free()
def join(g, obs):
    for o in obs:
        me = o.data
        if me.users > 1: o.data = me = me.copy()
        at = me.attributes.new('oco', 'FLOAT_VECTOR', 'POINT'); at.data.foreach_set('vector', [c for v in me.vertices for c in v.co])
        if 'UVMap' not in me.uv_layers: me.uv_layers.new(name='UVMap')
        if g == 'near' and hasattr(suwan, 'NEAR_BOOST'):      # 桌上的小东西贴图多分一些，不然杯子茶壶只有几十个像素
            k = suwan.NEAR_BOOST if max(o.dimensions) < .30 else 1.; me.attributes.new('boost', 'FLOAT', 'FACE').data.foreach_set('value', [k] * len(me.polygons))
        if 'Col' not in me.color_attributes: pass
        me.transform(o.matrix_world); o.parent = None; o.matrix_world = M()
    bpy.ops.object.select_all(action='DESELECT')
    for o in obs: o.select_set(True)
    bpy.context.view_layer.objects.active = obs[0]
    if len(obs) > 1: bpy.ops.object.join()
    o = bpy.context.view_layer.objects.active; o.name = o.data.name = g; cull(g, o.data); return o
for m in list(bpy.data.materials):       # 木纹布纹按每个零件自己的坐标走，合并以后也不变
    t = m.node_tree
    if not t: continue
    for n in [n for n in t.nodes if n.type == 'TEX_COORD']:
        a = t.nodes.new('ShaderNodeAttribute'); a.attribute_name = 'oco'
        for l in list(n.outputs['Object'].links): t.links.new(a.outputs['Vector'], l.to_socket)
sheer = next((o for o in new.get('curtain', []) if o.name.startswith('sheer')), None)
if sheer: new['curtain'].remove(sheer)
T = time.time(); J = {}
for g, obs in new.items():
    o = J[g] = join(g, obs); uv = o.data.uv_layers.new(name='bake'); o.data.uv_layers.active = uv; bpy.ops.object.select_all(action='DESELECT'); o.select_set(True); bpy.context.view_layer.objects.active = o
    bpy.ops.object.mode_set(mode='EDIT'); bpy.ops.mesh.select_all(action='SELECT')
    bpy.ops.uv.smart_project(angle_limit=math.radians(60), island_margin=0, area_weight=0, correct_aspect=False, scale_to_bounds=False)
    bpy.ops.uv.average_islands_scale()
    if 'boost' in o.data.attributes:
        bpy.ops.object.mode_set(mode='OBJECT'); L_ = o.data.uv_layers['bake'].data; K = [d.value for d in o.data.attributes['boost'].data]
        for p in o.data.polygons:
            if K[p.index] != 1.:
                for i in p.loop_indices: L_[i].uv *= K[p.index]
        bpy.ops.object.mode_set(mode='EDIT'); bpy.ops.mesh.select_all(action='SELECT'); bpy.ops.uv.select_all(action='SELECT')
    bpy.ops.uv.pack_islands(margin=2.2 / SIZE[g], margin_method='FRACTION', rotate=True, shape_method='AABB'); bpy.ops.object.mode_set(mode='OBJECT')
print('UV', round(time.time() - T, 1), {g: (len(o.data.vertices), len(o.data.polygons)) for g, o in J.items()}, flush=True)

if 'geo' in MODES:
    out = []
    for g, o in J.items():
        me = o.data.copy(); n = bpy.data.objects.new('x_' + g, me); sc.collection.objects.link(n); me.materials.clear()
        for u in [u.name for u in me.uv_layers if u.name != 'bake']: me.uv_layers.remove(me.uv_layers[u])
        for a in [a.name for a in me.attributes if a.name in ('oco', 'Col')]: me.attributes.remove(me.attributes[a])
        n.name = 'room_' + g; out.append(n)
    def bare(name, obs, uv=False):
        d = []
        for o in obs:
            me = o.data.copy(); n = bpy.data.objects.new('t', me); sc.collection.objects.link(n); me.transform(o.matrix_world); me.materials.clear(); d.append(n)
            if not uv:
                for u in [u.name for u in me.uv_layers]: me.uv_layers.remove(me.uv_layers[u])
        bpy.ops.object.select_all(action='DESELECT'); [x.select_set(True) for x in d]; bpy.context.view_layer.objects.active = d[0]
        if len(d) > 1: bpy.ops.object.join()
        d[0].name = 'room_' + name; out.append(d[0])
    for name, start in (('bulbs', 'bulb'), ('lampbulb', 'lbulb'), ('oven', 'ovin')):
        if any(o.name.startswith(start) for o in glow): bare(name, [o for o in glow if o.name.startswith(start)])
    if sheer: bare('sheer', [sheer], True)
    bare('sky', [skyo], True)
    for g, obs in GROUPS.items():            # 会拿起来的东西：自己的坐标，颜色在顶点上
        if g.startswith('prop:'):
            d = []
            for o in obs:
                me = o.data.copy(); n = bpy.data.objects.new('t', me); sc.collection.objects.link(n); me.transform(o.matrix_world); me.materials.clear(); d.append(n)
                for u in [u.name for u in me.uv_layers if u.name != 'Gloss']: me.uv_layers.remove(me.uv_layers[u])
            bpy.ops.object.select_all(action='DESELECT'); [x.select_set(True) for x in d]; bpy.context.view_layer.objects.active = d[0]
            if len(d) > 1: bpy.ops.object.join()
            d[0].name = 'room_prop_' + g[5:]; d[0].data.color_attributes.active_color_index = d[0].data.color_attributes.find('Col'); d[0].data.color_attributes.render_color_index = d[0].data.color_attributes.active_color_index; out.append(d[0])
    bpy.ops.object.select_all(action='DESELECT'); [o.select_set(True) for o in out]
    bpy.ops.export_scene.gltf(filepath=OUT + '/room.glb', export_format='GLB', use_selection=True, export_normals=False, export_materials='NONE', export_animations=False, export_yup=True, export_attributes=False, **({'export_vertex_color': 'ACTIVE', 'export_all_vertex_colors': False} if any(g.startswith('prop:') for g in GROUPS) else {}))
    print('GLB', os.path.getsize(OUT + '/room.glb'))
    for o in out: bpy.data.objects.remove(o)      # 副本留着会挡光
    g3 = lambda v: [round(v[0], 4), round(v[2], 4), round(-v[1], 4)]
    if hasattr(room, 'info'): json.dump(dict(room.info(g3, P), groups=list(J)), open(OUT + '/scene.json', 'w'), separators=(',', ':'))
    else: x, ww, z0, z1 = suwan.WIN; json.dump(dict(bulbs=[g3(p) for p in P], lamp=g3(suwan.LAMP), window=[x, (z0 + z1) / 2, -suwan.WALL_Y, ww, z1 - z0], decor=dict(desk=[-.72, .44], floor=[1.62, -.5, .84]), desk=suwan.DESK, deskEdge=.20, cat=g3(suwan.CAT) + [suwan._cat.YAW], sun=[.40, -.46, 1], view=suwan.VIEW, looks=suwan.LOOKS, bounds=suwan.BOUNDS, chair=suwan.CHAIR), open(OUT + '/scene.json', 'w'), separators=(',', ':'))

for g, obs in GROUPS.items():                # 会动的东西不参加烘焙，影子由页面画
    if g.startswith('prop:'):
        for o in obs: o.hide_render = True
modes = [m for m in MODES if m != 'geo']
if modes:
    with bpy.data.libraries.load(PERSON) as (a, b): b.objects = a.objects
    for o in b.objects:                    # 她投在椅子、桌面上的软影子；搁在桌上的手会动，不烘进去
        sc.collection.objects.link(o); bm = bmesh.new(); bm.from_mesh(o.data); mw = o.matrix_world
        bmesh.ops.delete(bm, geom=[f for f in bm.faces if (lambda c: c.y < -.17 and c.z > suwan.DESK - .04)(mw @ f.calc_center_median())], context='FACES'); bm.to_mesh(o.data); bm.free()
    m = kit._mats.get('sheer') or mat('sheer', 'ffffff'); t = m.node_tree; o_ = next(n for n in t.nodes if n.type == 'OUTPUT_MATERIAL'); mx = t.nodes.new('ShaderNodeMixShader'); tr = t.nodes.new('ShaderNodeBsdfTransparent'); mx.inputs[0].default_value = .30; t.links.new(tr.outputs[0], mx.inputs[1]); t.links.new(bsdf(m).outputs[0], mx.inputs[2]); t.links.new(mx.outputs[0], o_.inputs[0])
    c = sc.cycles; c.samples = SPP; c.use_adaptive_sampling = False; c.sample_clamp_indirect = 2.5; c.max_bounces = 6; c.diffuse_bounces = 4; c.caustics_reflective = c.caustics_refractive = False
    b = sc.render.bake; b.use_pass_direct = b.use_pass_indirect = b.use_pass_diffuse = b.use_pass_emit = b.use_pass_transmission = True; b.use_pass_glossy = False; b.margin = 6; b.margin_type = 'EXTEND'
    for mode in modes:
        suwan.lights(mode, P)
        for g, o in J.items():
            if PICK and g not in PICK: continue
            t0 = time.time(); s = int(SIZE[g] * RS); im = bpy.data.images.new(f'{g}_{mode}', s, s, alpha=False, float_buffer=True)
            for ma in {x for x in o.data.materials}:
                t = ma.node_tree; n = t.nodes.get('BAKE') or t.nodes.new('ShaderNodeTexImage'); n.name = 'BAKE'; n.image = im
                for q in t.nodes: q.select = False
                n.select = True; t.nodes.active = n
                for q in t.nodes:           # 画和照片用自己的 UV
                    if q.type == 'TEX_IMAGE' and q.name != 'BAKE' and not q.inputs[0].links: u = t.nodes.new('ShaderNodeUVMap'); u.uv_map = 'UVMap'; t.links.new(u.outputs[0], q.inputs[0])
            bpy.ops.object.select_all(action='DESELECT'); o.select_set(True); bpy.context.view_layer.objects.active = o
            bpy.ops.object.bake(type='COMBINED', use_clear=True); im.filepath_raw = f'{OUT}/{g}_{mode}.exr'; im.file_format = 'OPEN_EXR'; im.save(); print('BAKED', mode, g, s, round(time.time() - t0, 1), flush=True)
