"""把坐好的苏晚存成静态网格（预览构图、烘焙她投在椅子和桌上的影子用）。"""
import bpy, sys
S = sys.argv[sys.argv.index('--') + 1:]
src = open(S[0] + '/sip.py', encoding='utf-8').read(); src = src[:src.index('# ---------- 渲染 ----------')]
sys.argv = ['x', '--', 'x', '0', 'c', '100', '100', S[0] + '/sip_keys.py']; exec(src)
sc.frame_set(0); dg = bpy.context.evaluated_depsgraph_get(); keep = []
for o in meshes:
    me = bpy.data.meshes.new_from_object(o.evaluated_get(dg)); n = bpy.data.objects.new('P_' + o.name, me); n.matrix_world = o.matrix_world.copy(); keep.append(n)
bpy.data.libraries.write(S[1], set(keep), fake_user=True); print('PERSON', [(o.name, len(o.data.vertices), round(min((o.matrix_world @ v.co).z for v in o.data.vertices), 3)) for o in keep])
