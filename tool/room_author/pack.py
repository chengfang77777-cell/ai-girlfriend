"""把烘好的贴图、网格、动作收进应用：python pack.py <烘焙目录> <动作目录> <房间id> [webp质量]"""
import sys, os, shutil, glob, json, struct
import numpy as np
from scipy.ndimage import distance_transform_edt, binary_erosion
from PIL import Image, ImageDraw
B, M_, ID = sys.argv[1:4]; Q = int(sys.argv[4]) if len(sys.argv) > 4 else 88
H = os.path.dirname(os.path.abspath(__file__)); D = os.path.join(H, '../../assets/scenes', ID); os.makedirs(D, exist_ok=True)
def islands(size):
    '每组网格的贴图上哪些像素真的用到了（按 room.glb 里的 UV 画出来）'
    b = open(B + '/room.glb', 'rb').read(); n = struct.unpack('<I', b[12:16])[0]; j = json.loads(b[20:20 + n]); d = b[28 + n:]; out = {}
    def acc(i, c): a = j['accessors'][i]; v = j['bufferViews'][a['bufferView']]; return np.frombuffer(d, {5126: 'f4', 5123: 'u2', 5125: 'u4'}[a['componentType']], a['count'] * c, v.get('byteOffset', 0) + a.get('byteOffset', 0)).reshape(-1, c)
    for m in j['meshes']:
        g = m['name'].split('.')[0]; p = m['primitives'][0]
        if g in size: w, h = size[g]; uv = acc(p['attributes']['TEXCOORD_0'], 2) * (w, h) - .5; im = Image.new('L', (w, h)); dr = ImageDraw.Draw(im); [dr.polygon([tuple(q) for q in uv[t]], fill=255) for t in acc(p['indices'], 1).reshape(-1, 3)]; out[g] = np.asarray(im) > 0
    return out
def bleed(im, used, reach=12):
    """每一块最外面一圈像素是跟空白处混过的，偏暗，缩小显示时会变成断断续续的黑线：用里面的颜色重填，并往外多扩几个像素"""
    a = np.asarray(im.convert('RGB')).copy(); core = binary_erosion(used, np.ones((3, 3)), iterations=ERODE); d, (y, x) = distance_transform_edt(~core, return_indices=True)
    k = ~core & np.where(used, d <= ERODE * 1.5 + .1, d <= reach); a[k] = a[y[k], x[k]]; return Image.fromarray(a)
ERODE = 2; PNG = {os.path.basename(f)[:-4]: f for f in glob.glob(B + '/*.png')}; USED = islands({n.rsplit('_', 1)[0]: Image.open(f).size for n, f in PNG.items()})
for n, f in PNG.items(): bleed(Image.open(f), USED[n.rsplit('_', 1)[0]]).save(f'{D}/{n}.webp', quality=Q, method=5)
SKY = 'sky' if ID == 'suwan' else f'sky_{ID}'
for m in ('day', 'dusk', 'night', 'late'): Image.open(f'{H}/art/{SKY}_{"night" if m == "late" else m}.png').save(f'{D}/sky_{m}.webp', quality=88, method=5)
for a, b in ((B + '/room.glb', 'room.glb'), (B + '/scene.json', 'scene.json'), (M_ + f'/room_{ID}_motion.json', 'motion.json')):
    if os.path.exists(a): shutil.copy(a, f'{D}/{b}')
for f in glob.glob(M_ + '/sit_*.vrma'): shutil.copy(f, D)
print(ID, len(os.listdir(D)), 'files', round(sum(os.path.getsize(f'{D}/{f}') for f in os.listdir(D)) / 1e6, 1), 'MB')
