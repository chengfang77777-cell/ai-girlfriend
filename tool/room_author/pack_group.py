"""只换房间里的一组（比如只改了窗帘）：把这组的网格和四张贴图换进应用，别的一点不动。
python pack_group.py <烘焙目录> <房间id> <组>

烘焙目录里要有：bake.py 用 geo 模式导出的 room.glb，和 PICK 这一组烘好、denoise.py 去过噪的 <组>_<模式>.png"""
import json, os, struct, sys
import numpy as np
from PIL import Image, ImageDraw
from scipy.ndimage import binary_erosion, distance_transform_edt

BAKED, ROOM, GROUP = sys.argv[1:4]
HOME = os.path.join(os.path.dirname(os.path.abspath(__file__)), '../../assets/scenes', ROOM)


def load(path):
    b = open(path, 'rb').read()
    n = struct.unpack('<I', b[12:16])[0]
    return json.loads(b[20:20 + n]), bytearray(b[28 + n:])


def primitive(gltf):
    return next(m for m in gltf['meshes'] if m['name'].split('.')[0].removeprefix('room_') == GROUP)['primitives'][0]


def read(gltf, data, index):
    a = gltf['accessors'][index]
    v = gltf['bufferViews'][a['bufferView']]
    width = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3}[a['type']]
    kind = {5126: 'f4', 5123: 'u2', 5125: 'u4'}[a['componentType']]
    return np.frombuffer(bytes(data), kind, a['count'] * width, v.get('byteOffset', 0) + a.get('byteOffset', 0)).reshape(-1, width)


new, new_data = load(BAKED + '/room.glb')
old, old_data = load(HOME + '/room.glb')
source, target = primitive(new), primitive(old)
uv, faces = read(new, new_data, source['attributes']['TEXCOORD_0']), read(new, new_data, source['indices']).reshape(-1, 3)
for index, slot in [(i, ('attributes', k)) for k, i in source['attributes'].items()] + [(source['indices'], ('indices',))]:
    rows, a = read(new, new_data, index), dict(new['accessors'][index])
    where = target['attributes'][slot[1]] if len(slot) > 1 else target['indices']
    raw = rows.tobytes()
    view = old['bufferViews'][old['accessors'][where]['bufferView']]
    shared = sum(x.get('bufferView') == old['accessors'][where]['bufferView'] for x in old['accessors']) > 1
    if len(raw) <= view['byteLength'] and not shared:     # 原来的位置放得下就放回原处，文件不变大
        at = view.get('byteOffset', 0)
        old_data[at:at + len(raw)] = raw
        view['byteLength'] = len(raw)
        a['bufferView'] = old['accessors'][where]['bufferView']
    else:
        old_data += b'\0' * (-len(old_data) % 4)
        old['bufferViews'].append({'buffer': 0, 'byteOffset': len(old_data), 'byteLength': len(raw), 'target': view.get('target', 34962)})
        old_data += raw
        a['bufferView'] = len(old['bufferViews']) - 1
    a.pop('byteOffset', None)
    old['accessors'][where] = a
old_data += b'\0' * (-len(old_data) % 4)
old['buffers'][0]['byteLength'] = len(old_data)
text = json.dumps(old, separators=(',', ':'), ensure_ascii=False).encode()
text += b' ' * (-len(text) % 4)
with open(HOME + '/room.glb', 'wb') as f:
    f.write(struct.pack('<4sII', b'glTF', 2, 28 + len(text) + len(old_data)) + struct.pack('<I4s', len(text), b'JSON') + text + struct.pack('<I4s', len(old_data), b'BIN\0') + old_data)

for mode in ('day', 'dusk', 'night', 'late'):
    image = Image.open(f'{BAKED}/{GROUP}_{mode}.png').convert('RGB')
    used = Image.new('L', image.size)
    draw = ImageDraw.Draw(used)
    for t in uv[faces] * image.size - .5:
        draw.polygon([tuple(q) for q in t], fill=255)
    used, a = np.asarray(used) > 0, np.asarray(image).copy()      # 边上一圈混过空白、偏暗，用里面的颜色重填（同 pack.py）
    core = binary_erosion(used, np.ones((3, 3)), iterations=2)
    d, (y, x) = distance_transform_edt(~core, return_indices=True)
    k = ~core & np.where(used, d <= 3.1, d <= 12)
    a[k] = a[y[k], x[k]]
    Image.fromarray(a).save(f'{HOME}/{GROUP}_{mode}.webp', quality=88, method=5)
print(ROOM, GROUP, len(uv), 'vertices')
