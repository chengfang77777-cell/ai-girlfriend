"""把烘出来的 EXR 去噪、转成 sRGB 的 PNG（用 Blender 自带的 OpenImageDenoise）。
blender -b --python denoise.py -- <目录>"""
import bpy, sys, glob, os
import numpy as np
D = sys.argv[sys.argv.index('--') + 1]; bpy.ops.wm.read_homefile(use_empty=True); sc = bpy.context.scene
g = bpy.data.node_groups.new('dn', 'CompositorNodeTree'); sc.compositing_node_group = g; g.interface.new_socket('Image', in_out='OUTPUT', socket_type='NodeSocketColor')
im = g.nodes.new('CompositorNodeImage'); dn = g.nodes.new('CompositorNodeDenoise'); out = g.nodes.new('NodeGroupOutput')
g.links.new(im.outputs[0], dn.inputs[0]); g.links.new(dn.outputs[0], out.inputs[0])
cam = bpy.data.objects.new('c', bpy.data.cameras.new('c')); sc.collection.objects.link(cam); sc.camera = cam
sc.render.engine = 'BLENDER_WORKBENCH'; sc.view_settings.view_transform = 'Standard'; sc.render.use_compositing = True; sc.render.image_settings.file_format = 'OPEN_EXR'; sc.render.image_settings.color_mode = 'RGB'; sc.render.image_settings.color_depth = '32'
for f in sorted(x for x in glob.glob(D + '/*.exr') if not x.endswith('_dn.exr')):
    # Blender 存 EXR 时已经按 sRGB 编码过（拿 0.2 试过，文件里是 0.485），读的时候要按 sRGB 解回来
    i = bpy.data.images.load(f); i.colorspace_settings.name = 'sRGB'; im.image = i; sc.render.resolution_x, sc.render.resolution_y = i.size; sc.render.resolution_percentage = 100; sc.render.filepath = D + '/_dn.exr'
    bpy.ops.render.render(write_still=True); size = tuple(i.size); bpy.data.images.remove(i)
    # 高光收一下：0.55 以下不动，往上慢慢压到 1，台灯底下、阳光里才有层次，不是一片死白
    d = bpy.data.images.load(D + '/_dn.exr'); d.colorspace_settings.name = 'Linear Rec.709'; a = np.empty(size[0] * size[1] * 4, np.float32); d.pixels.foreach_get(a); bpy.data.images.remove(d); a = a.reshape(-1, 4)
    c = np.clip(a[:, :3], 0, None); m = c.max(1, keepdims=True); k = np.where(m > .55, .55 + .45 * (1 - np.exp(-(m - .55) / .45)), m) / np.maximum(m, 1e-6); c = c * k
    a[:, :3] = np.where(c <= .0031308, c * 12.92, 1.055 * np.maximum(c, 1e-8) ** (1 / 2.4) - .055); a[:, 3] = 1
    o = bpy.data.images.new('o', *size, alpha=False); o.colorspace_settings.name = 'Non-Color'; o.pixels.foreach_set(a.ravel()); o.filepath_raw = f[:-4] + '.png'; o.file_format = 'PNG'; o.save(); bpy.data.images.remove(o); print('DN', os.path.basename(f), size, flush=True)
if os.path.exists(D + '/_dn.exr'): os.remove(D + '/_dn.exr')
