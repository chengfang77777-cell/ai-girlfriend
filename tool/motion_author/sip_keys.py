R1=V((-.225,-.262,DESK+.030)); LW=V((.170,-.280,DESK+.030))   # 两只手平时放在桌上的手腕位置
def hold(cupbase,up,hd):
    '握着杯子时手腕在哪：hd 是手指朝向，掌心贴杯身'
    palm=up.cross(hd).normalized()*1.0; hd=(hd-up*hd.dot(up)).normalized(); palm=up.cross(hd).normalized()
    # 拇指朝上(up)=hd×palm → palm=up×hd
    c=cupbase+up*GH; return c-hd*AX[0]-palm*AX[1], hd, palm
HG=V((.30,-.95,0)).normalized()       # 拿杯子时手指朝前
HM=V((.80,-.60,0)).normalized()       # 送到嘴边时手指朝左前
tilt=lambda a:Q(X,math.radians(-a))   # 杯口朝自己倾
def pose(t):
    br=math.sin(2*math.pi*(3*t/DUR)); sip=track(t,[(2.55,0.),(3.05,1.),(3.95,1.),(4.35,0.)])
    reach=track(t,[(.75,0.),(1.45,1.),(1.9,1.),(2.6,0.),(5.0,0.),(5.95,1.),(6.35,1.),(7.2,0.)])
    after=track(t,[(4.1,0.),(4.6,1.),(5.1,1.),(5.6,0.)])
    look=track(t,[(.35,0.),(.70,1.),(1.7,1.),(2.2,0.),(4.95,0.),(5.35,1.),(6.2,1.),(6.7,0.)])   # 看杯子
    up_=track(t,[(3.9,0.),(4.5,1.),(5.0,1.),(5.4,0.)])                                         # 喝完抬眼
    pb[B('C_Hips')].location=REST[B('C_Hips')].to_3x3().inverted()@V((osc(t,(.0015,1,0)),0,-SEAT))
    lean=6+reach*5-sip*3-after*4
    rot(B('C_Hips'),(X,-3+osc(t,(.3,1,1)))); 
    rot(B('C_Spine'),(X,lean*.5),(Z,reach*2),(Y,osc(t,(.4,1,.5)))); rot(B('C_Chest'),(X,lean*.35-br*.5),(Z,reach*3.5)); rot(B('C_UpperChest'),(X,lean*.15-br*.6),(Z,reach*2))
    hp=16-look*2-sip*24-up_*15+osc(t,(.6,2,.3),(.4,3,1)); hy=-look*14+osc(t,(.8,1,2),(.4,2,0)); hr=-look*3+after*5+osc(t,(.5,1,1))
    rot(B('C_Neck'),(X,hp*.4),(Z,hy*.4),(Y,hr*.4)); rot(B('C_Head'),(X,hp*.6),(Z,hy*.6),(Y,hr*.6))
    ey=track(t,[(.25,0.),(.40,1.),(1.75,1.),(1.95,0.),(4.9,0.),(5.05,1.),(6.3,1.),(6.5,0.)])
    for s in 'LR':
        n=f'J_Adj_{s}_FaceEye'
        if n in pb: rot(n,(X,6*(1-ey)-up_*6+ey*5),(Z,-ey*7))
    for s,g in (('L',1),('R',-1)):
        a=-86 if s=='L' else -84
        rot(B(s+'_UpperLeg'),(X,a),(Z,g*3)); rot(B(s+'_LowerLeg'),(X,84 if s=='L' else 98)); rot(B(s+'_Foot'),(X,2 if s=='L' else -10))
        sh=br*.9+(reach*2.5 if s=='R' else 0)+sip*(5 if s=='R' else 0)-after*1.5
        rot(B(s+'_Shoulder'),(Y,-g*sh),(Z,g*(-3)-(reach*4 if s=='R' else 0)))
        for k,d in (('Front',-62),('Side',-30),('Back',15)): rot(f'J_Sec_{s}_Skirt{k}_01',(X,d))
    upd()
    Hm=pb[B('C_Head')].matrix@REST[B('C_Head')].inverted(); lip=Hm@MOUTH
    # 杯子的几个关键位置：桌上 → 嘴边 → 胸前停一下 → 放回桌上
    ta=track(t,[(2.5,0.),(3.0,16.),(3.45,34.),(3.8,34.),(4.3,8.),(4.9,0.)]); up=tilt(ta)@Z
    yaw=track(t,[(1.8,0.),(2.8,1.),(4.1,1.),(5.6,0.)]); hd0=HG.lerp(HM,yaw).normalized(); hd=tilt(ta)@hd0
    rimv=tilt(ta)@V((0,1,0)); mouthbase=lip-up*(CH-.003)-rimv*(.031)+V((0,-.001,0))
    near=lip+V((-.045,-.17,-.20)); mid1=CUP0+V((-.01,.03,.10)); 
    if t<=1.85: cb=CUP0.copy()
    elif t<4.0: 
        m=track(t,[(1.85,0.),(2.95,1.)]); arc=math.sin(math.pi*m); cb=CUP0.lerp(mouthbase,m)+V((-.012,-.035,.012))*arc
    elif t<4.85: m=track(t,[(4.0,0.),(4.75,1.)]); cb=mouthbase.lerp(near,m)
    else: m=track(t,[(5.05,0.),(6.05,1.)]); cb=near.lerp(CUP0,m)+V((0,-.01,.02))*math.sin(math.pi*m)
    cup.location=cb; cup.rotation_quaternion=tilt(ta) if t>1.85 else Q()
    hw,hdir,palm=hold(cb,up,hd); g0,gd,gp=hold(CUP0,Z,HG)
    rest_d=V((.10,-.98,-.10)).normalized(); rest_p=V((.25,.0,-1)).normalized()
    if t<1.7: 
        k=track(t,[(.72,0.),(1.25,1.)]); ap=g0-gp*.046+V((-.004,.022,.004))
        w=bez(t,[(.75,R1),(1.02,R1.lerp(ap,.45)+V((-.012,.0,.030))),(1.38,ap),(1.7,g0)]) if t>.75 else R1.copy()
        hdir=rest_d.slerp(gd,k); palm=rest_p.slerp(gp,k)
    elif t<6.14: w=hw
    else:
        k=track(t,[(6.55,0.),(7.25,1.)]); ap=g0-gp*.046+V((-.004,.022,.004))
        w=bez(t,[(6.14,g0),(6.52,ap),(6.88,R1.lerp(ap,.45)+V((-.010,.0,.026))),(7.35,R1)])
        hdir=gd.slerp(rest_d,k); palm=gp.slerp(rest_p,k)
    w=w+V((0,0,0)); el=track(t,[(1.8,0.),(2.8,1.),(4.2,1.),(5.6,0.)])
    tw,rc=armik('R',w,V((-.75,.25,-1)).lerp(V((-.85,.0,-1.1)),el),hdir,palm)
    armik('L',LW+V((0,0,br*.0006)),V((.8,.25,-1)),V((-.45,-.89,-.10)),V((-.2,0,-1)))
    o=track(t,[(.78,0.),(1.25,1.),(6.6,1.),(7.25,0.)])            # 手张开的程度
    th=track(t,[(1.48,0.),(1.88,1.),(5.92,1.),(6.32,0.)])          # 握住的程度
    relax=(V((.75,.60,.25)),V((.88,.42,.22)),V((.92,.33,.20))); wrap=(V((.62,.30,.72)),V((.30,.10,.95)),V((.62,.0,.78))); openT=(V((.18,.80,.42)),V((.22,.76,.50)),V((.30,.70,.55)))
    fingers('R',24-12*o,1.5,[r.lerp(op,o).lerp(w_,th) for r,w_,op in zip(relax,wrap,openT)],th)
    fingers('L',20+osc(t,(2,2,0),(1.5,3,1)),1.5,relax)
    # 表情
    K=face.data.shape_keys.key_blocks
    def blink(c): return max(0,1-abs(t-c)/.085)
    e=max(blink(.33),blink(1.95),blink(4.95),blink(7.4),sip*.0+track(t,[(2.95,0.),(3.3,.75),(3.75,.75),(4.05,0.)]))
    K['Fcl_EYE_Close'].value=e; K['Fcl_EYE_Close'].keyframe_insert('value')
    K['Fcl_MTH_Fun'].value=.15+after*.55; K['Fcl_MTH_Fun'].keyframe_insert('value')
    K['Fcl_MTH_U'].value=track(t,[(2.7,0.),(2.95,.35),(3.85,.35),(4.1,0.)]); K['Fcl_MTH_U'].keyframe_insert('value')
    return tw,rc
