"""苏晚坐在宿舍书桌前：喝咖啡、改论文、托腮、摸橘猫，加上大家都会的那些。
blender -b --python room_suwan.py -- <输出目录> [动作,..|person:<存到哪.blend>]"""
import os; HERE = os.path.dirname(os.path.abspath(__file__))
CFG = dict(id='suwan', chin_rest=(-.245, 56), chin_side=-4, chin_low=-7, chin_lean=(16., 21., 26., 31., 36., 41.), chin_out=.085, chin_fwd=.06, back_off='R', rest=dict(body=dict(lean=7, tilt=8, fwd=.06, hp=-13, hr=5, side=-1, shL=(-3, -1), shR=(-3, -1)), L=(.170, -.345, -.52, -.85, 'flat'), R=(-.245, -.305, .02, -1, 'flat')), chin_swing=(.13, -.03), model='senpai.vrm', cross=(.010, .013), seat=.352, desk=.700, builtin=True, window=(-1.3, 2.2, 1.5), lookdown=(.075, -.42, .707), cat=dict(at=(.430, -.418, .7178), range=(.014, .100)), floor=.0128, style=dict(happy='clasp', angry='cross', wave=1., energy=1., tilt=6))
exec(open(os.path.join(HERE, 'stage.py'), encoding='utf-8').read())
PROPS['cup'] = Prop((-.150, -.474, DESK + .004), cyl(.112, (.0276, 0), (.0305, .24), (.0332, .66), (.0337, .88), (.0364, .92), (.0364, .96), (.0335, 1)), shadow=.13, hot=.116)
PROPS['pen'] = Prop((.090, -.418, DESK + .0098), rod(.125), aim((-.643, -.766, 0)))      # 平时搁在论文上，笔尖朝着她
G = Grip('cup', .050); PEN = Pen('pen', DESK + .0066, (.098, .034, .062, -.372, .013))
@clip('sit_sip', 8.6, busy=(1.3, 6.2))
def sip(t, D): return sip_clip(t, D, G)
@clip('sit_write', 12.0, busy=(1.4, 10.3))
def write(t, D): return PEN.clip(t, D)
@clip('sit_chin', 9.0)
def chin(t, D): return chin_clip(t, D, 'L')
main()
