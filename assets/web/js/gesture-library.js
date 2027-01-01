// 身体动作库：真人动作捕捉片段（Mixamo 下载的 FBX 转成的 .vrma，加上原有的几个动作文件），按她自己的身材
// 修正后播放。每个动作截取有用的一段，前后在关节角度里过渡到待机（抬上臂、弯肘先走，往里拧后到，手走一条
// 绕开身体的弧线），手要贴住的地方（托下巴、捂嘴、按胸口）按她的身材吸过去，手扎进脸或身体的帧往外推，
// 见 buildMocapClip。生成的是普通的 THREE.AnimationClip（只含归一化人形骨骼的轨道），交给 vrm_viewer.html
// 里原有的混合器播放；片段的第一帧和最后一帧都是待机动作 0 秒的姿势，开始和结束都只要很短的淡入淡出。
//
// 原来还有一批代码现算的动作（比心、嘘、叉腰、歪头、伸懒腰……），2026-11-16 按用户要求全部删掉，只留真人动作。
//
// 坐标约定（模型自己的空间，三个方向按骨骼位置算出来，不依赖 VRM 版本）：
//   L = 她的左边（左上臂 - 右上臂），U = 上，F = 她的正前方 = L × U。
//   某一侧手臂的“外侧” o：左手 = L，右手 = -L。手上、身上的偏移都写成 [o, u, f]（外、上、前）。
(function () {
  'use strict';

  const FINGERS = ['Thumb', 'Index', 'Middle', 'Ring', 'Little'];
  const FINGER_JOINTS = {
    Thumb: ['Metacarpal', 'Proximal', 'Distal'],
    Index: ['Proximal', 'Intermediate', 'Distal'],
    Middle: ['Proximal', 'Intermediate', 'Distal'],
    Ring: ['Proximal', 'Intermediate', 'Distal'],
    Little: ['Proximal', 'Intermediate', 'Distal'],
  };

  const smooth = u => u * u * (3 - 2 * u);
  const clamp01 = u => Math.min(1, Math.max(0, u));
  const K = {
    /** a→b 之间从 0 平滑升到 1 */
    ramp: (t, a, b) => smooth(clamp01((t - a) / (b - a))),
    /** 从一个姿势过渡到另一个（a→b），三组关节错开：抬上臂、往前、弯肘先走，往里拧后到，手腕最后 */
    arrive: (t, a, b) => ({
      lift: K.ramp(t, a, a + 0.9 * (b - a)),
      turn: K.ramp(t, a + 0.2 * (b - a), b),
      hand: K.ramp(t, a + 0.3 * (b - a), b),
    }),
  };

  // ---------- 动作捕捉片段 ----------
  // 真人动作：Mixamo 下载的 FBX 用 tool/mixamo_to_vrma.py 转成 .vrma（文件名 mx_ 开头），加上原有的几个动作文件，
  // 都在 assets/animations/。每个：{file, from, to, emotion, repeat?, touch?}
  //   from / to：截取源动作的哪一段（秒），去掉开头结尾的空站和过长的部分。repeat：这一段连着放几遍。
  //   touch：手要贴住的地方 [{side, at, grip, off, near, far}]。动捕演员是正常人的比例，动漫模型头大、脖子短，
  //     托下巴会托到喉咙、捂嘴会捂到下巴。手上 grip 点离 at 的表面点不到 far 米时开始往那里吸，不到 near 米时完全贴上。
  // 播放前按她的身材生成：开头在待机姿势停一下 → 在关节角度里过渡到动作第一帧 → 动作（贴住该贴的地方、
  // 手扎进脸或身体的帧往外推）→ 在关节角度里过渡回待机。
  const M = {};
  M.nod = {file: 'mx_hard_head_nod.vrma', from: 0, to: 1.0, emotion: 'neutral'};
  M.agree = {file: 'mx_agreeing.vrma', from: 0.7, to: 4.3, emotion: 'happy'};
  M.think = {file: 'mx_thinking.vrma', from: 0, to: 4.7, emotion: 'neutral',
    touch: [{side: 'R', at: 'chin', grip: 'knuckle', off: [0, -0.012, 0.02], near: 0.06, far: 0.15}]};
  M.shrug = {file: 'mx_shrugging.vrma', from: 0.1, to: 2.2, emotion: 'neutral'};
  M.laugh = {file: 'mx_laughing.vrma', from: 0.2, to: 4.6, emotion: 'happy'};
  M.blow_kiss = {file: 'mx_blow_a_kiss.vrma', from: 0, to: 3.2, emotion: 'happy',
    touch: [{side: 'R', at: 'mouth', grip: 'indexMid', off: [0, 0, 0.015], near: 0.05, far: 0.13}]};
  M.cheer = {file: 'mx_cheering.vrma', from: 0, to: 2.9, emotion: 'happy'};
  M.point = {file: 'mx_pointing.vrma', from: 0.1, to: 2.65, emotion: 'neutral'};
  M.bow = {file: 'mx_quick_formal_bow.vrma', from: 0, to: 1.9, emotion: 'thankful'};
  // 原片吓一跳以后会转身往后看两秒；聊天时她不该背过身去，只留吓一跳那一下
  M.surprised = {file: 'mx_reacting.vrma', from: 0.2, to: 1.1, emotion: 'surprised'};
  M.salute = {file: 'mx_salute.vrma', from: 0, to: 2.7, emotion: 'happy'};
  M.explain = {file: 'mx_talking.vrma', from: 1.0, to: 6.1, emotion: 'neutral'};
  M.wave_bye = {file: 'mx_waving.vrma', from: 0.15, to: 3.6, emotion: 'happy'};
  // 原有的动作文件：一样截取、过渡、修正
  M.greeting = {file: 'Standing Greeting.vrma', from: 0.9, to: 4.3, emotion: 'happy'};
  M.thankful = {file: 'Thankful.vrma', from: 0, to: 2.9, emotion: 'thankful',
    touch: [{side: 'R', at: 'sternum', grip: 'palm', off: [-0.02, 0, 0.012], near: 0.05, far: 0.12}]};
  M.angry = {file: 'angry.vrma', from: 0.5, to: 6.5, emotion: 'angry'};
  M.yawn = {file: 'Yawn.vrma', from: 2.8, to: 8.3, emotion: 'neutral'};
  M.clap = {file: 'clapping.vrma', from: 0, to: 1.4, repeat: 2, emotion: 'happy'};
  M.clapping = {...M.clap};
  M.refuse = {file: 'Shaking Head No.vrma', from: 0, to: 1.9, emotion: 'neutral'};
  M.shake_head = {...M.refuse};

  // 每个动作的中文说明（给提示词和设置页用）
  const LABELS = {
    nod: '点头', agree: '连连点头', think: '托下巴想', shrug: '摊手', laugh: '笑得前仰后合',
    blow_kiss: '飞吻', cheer: '欢呼', point: '指一下', bow: '鞠躬', surprised: '吓一跳', salute: '敬礼',
    explain: '边说边比划', wave_bye: '挥手', greeting: '打招呼', thankful: '感谢', angry: '生气',
    yawn: '打哈欠', clap: '鼓掌', clapping: '鼓掌', refuse: '摇头', shake_head: '摇头',
  };

  // ---------- 计算 ----------
  const cache = new WeakMap();
  const withColliders = new WeakSet();

  function lib(THREE) {
    const V = (x = 0, y = 0, z = 0) => new THREE.Vector3(x, y, z);
    const Q = () => new THREE.Quaternion();

    /** 模型空间（vrm.scene 的本地空间）下的世界矩阵/位置/朝向。 */
    function nativeMatrix(vrm, node) {
      const inv = new THREE.Matrix4().copy(vrm.scene.matrixWorld).invert();
      return inv.multiply(node.matrixWorld);
    }
    function nativePos(vrm, node) {
      return V().setFromMatrixPosition(nativeMatrix(vrm, node));
    }
    function nativeQuat(vrm, node) {
      const m = nativeMatrix(vrm, node);
      const q = Q(), p = V(), s = V();
      m.decompose(p, q, s);
      return q;
    }

    function savePose(vrm) {
      const pose = new Map();
      for (const name of Object.keys(vrm.humanoid.humanBones)) {
        const n = vrm.humanoid.getNormalizedBoneNode(name);
        if (n) pose.set(n, {q: n.quaternion.clone(), p: n.position.clone()});
      }
      return pose;
    }
    function restorePose(pose) {
      for (const [n, v] of pose) { n.quaternion.copy(v.q); n.position.copy(v.p); }
    }

    /**
     * 分析模型：坐标轴、骨骼长度、手上的接触点、脸和身体表面的关键点（都在各自骨骼的
     * 静止坐标里，跟着骨骼走）。结果按模型缓存。
     */
    function analyze(vrm) {
      if (cache.has(vrm)) return cache.get(vrm);
      const h = vrm.humanoid;
      const saved = savePose(vrm);
      h.resetNormalizedPose();
      h.update();
      vrm.scene.updateMatrixWorld(true);
      const node = n => h.getNormalizedBoneNode(n);
      const pos = n => nativePos(vrm, node(n));

      const L = pos('leftUpperArm').sub(pos('rightUpperArm'));
      const U = V(0, 1, 0);
      L.addScaledVector(U, -L.dot(U)).normalize();
      const F = V().crossVectors(L, U).normalize();
      const axes = {L, U, F};

      // ---- 顶点：静止姿势下的位置、所属部位 ----
      const rawToHuman = new Map();
      for (const name of Object.keys(h.humanBones)) {
        const raw = h.getRawBoneNode(name);
        if (raw) rawToHuman.set(raw, name);
      }
      const ancestorOf = bone => {
        let b = bone;
        while (b && !rawToHuman.has(b)) b = b.parent;
        return b ? rawToHuman.get(b) : null;
      };
      const invScene = new THREE.Matrix4().copy(vrm.scene.matrixWorld).invert();
      const verts = [];  // {p: Vector3(模型空间), bone: 人形骨骼名, soft: 是否头发/裙子这类摆动骨骼, kind}
      const seen = new Set();
      vrm.scene.traverse(o => {
        // 同一个网格按材质拆成多段时共用同一份顶点数据，只算一次
        if (!o.isSkinnedMesh || seen.has(o.geometry.attributes.position)) return;
        seen.add(o.geometry.attributes.position);
        const kind = /face/i.test(o.name) ? 'face' : /hair/i.test(o.name) ? 'hair' : 'body';
        const geo = o.geometry;
        const sIdx = geo.attributes.skinIndex, sW = geo.attributes.skinWeight;
        const count = geo.attributes.position.count;
        const toNative = invScene.clone().multiply(o.matrixWorld);
        const normalMat = new THREE.Matrix3().getNormalMatrix(toNative);
        const nAttr = geo.attributes.normal;
        const v = V();
        for (let i = 0; i < count; i++) {
          let best = 0, bw = -1;
          for (let k = 0; k < 4; k++) {
            const w = sW.getComponent(i, k);
            if (w > bw) { bw = w; best = sIdx.getComponent(i, k); }
          }
          const bone = o.skeleton.bones[best];
          const human = ancestorOf(bone);
          if (!human) continue;
          o.getVertexPosition(i, v);
          const n = nAttr ? V().fromBufferAttribute(nAttr, i).applyMatrix3(normalMat).normalize() : null;
          verts.push({p: v.clone().applyMatrix4(toNative), n, bone: human, soft: !rawToHuman.has(bone), kind});
        }
      });

      const bonePos = {};
      for (const name of Object.keys(h.humanBones)) if (node(name)) bonePos[name] = pos(name);

      // 在某根骨骼的静止坐标里，从 q 点沿 d 方向找最外面的表面（半径 r 以内的顶点）
      const groups = {
        head: v => v.bone === 'head' || v.bone === 'leftEye' || v.bone === 'rightEye' || v.bone === 'jaw',
        face: v => (v.bone === 'head' || v.bone === 'jaw') && v.kind === 'face',
        torso: v => ['chest', 'upperChest', 'spine', 'neck'].includes(v.bone),
        hips: v => ['hips', 'spine', 'leftUpperLeg', 'rightUpperLeg'].includes(v.bone),
      };
      function extent(anchor, group, q, d, r, start = -1) {
        const origin = bonePos[anchor];
        let best = start, found = false;
        const rel = V(), perp = V();
        for (const v of verts) {
          if (!groups[group](v)) continue;
          rel.subVectors(v.p, origin).sub(q);
          const t = rel.dot(d);
          perp.copy(rel).addScaledVector(d, -t);
          if (perp.length() < r && t > best) { best = t; found = true; }
        }
        return found ? q.clone().addScaledVector(d, best) : null;
      }
      const sideVec = side => side === 'L' ? L.clone() : L.clone().negate();

      // ---- 脸（头骨静止坐标）----
      const head = bonePos.head;
      const eyeMid = bonePos.leftEye && bonePos.rightEye
        ? bonePos.leftEye.clone().add(bonePos.rightEye).multiplyScalar(0.5).sub(head)
        : U.clone().multiplyScalar(0.06).addScaledVector(F, 0.04);
      // 下巴底：脸部网格在正中线附近、靠前半边的最低点（眼球、口腔这些在脑袋里面的点不算）
      let chinBottom = null;
      {
        const eyeS = eyeMid.dot(L), eyeF = eyeMid.dot(F), eyeU = eyeMid.dot(U);
        const rel = V();
        for (const v of verts) {
          if (!groups.face(v)) continue;
          rel.subVectors(v.p, head);
          const s = rel.dot(L) - eyeS, f = rel.dot(F) - eyeF, u = rel.dot(U) - eyeU;
          if (Math.abs(s) > 0.012 || f < 0.02 || u > -0.02) continue;
          if (!chinBottom || u < chinBottom.dot(U) - eyeU) chinBottom = rel.clone();
        }
      }
      chinBottom = chinBottom || eyeMid.clone().addScaledVector(U, -0.07);
      const eyeUp = eyeMid.dot(U), chinUp = chinBottom.dot(U);
      const mouthUp = chinUp + 0.3 * (eyeUp - chinUp);
      const midAt = (up, fwdBack = 0) => eyeMid.clone().addScaledVector(U, up - eyeUp).addScaledVector(F, -fwdBack);
      const mouth = extent('head', 'face', midAt(mouthUp, 0.03), F, 0.007) || midAt(mouthUp);
      const chin = chinBottom.clone();
      const forehead = extent('head', 'head', midAt(eyeUp + 0.03, 0.04), F, 0.02) || midAt(eyeUp + 0.03);
      const face = {eyeMid, chinBottom, chin, mouth, forehead, side: {}};
      for (const side of ['L', 'R']) {
        const o = sideVec(side);
        const eyeBone = bonePos[side === 'L' ? 'leftEye' : 'rightEye'];
        const eyeQ = eyeBone ? eyeBone.clone().sub(head).addScaledVector(F, -0.03) : eyeMid.clone().addScaledVector(o, 0.03);
        const eye = extent('head', 'head', eyeQ, F, 0.009) || eyeQ;
        const cheekQ = midAt((eyeUp + mouthUp) / 2, 0.04).addScaledVector(o, 0.04);
        const cheek = extent('head', 'head', cheekQ, F, 0.008) || cheekQ;
        const earQ = midAt(eyeUp - 0.012, 0.03);
        const ear = extent('head', 'head', earQ, o, 0.02) || earQ.clone().addScaledVector(o, 0.08);
        // 脸红画在哪：眼睛下面那块脸颊。只认脸的网格（cheek 那个点可能落在垂下来的鬓发上），
        // 再量一下这块脸颊往外侧斜了多少，贴上去的那片才顺着脸的弧度。
        const faceDepth = s => {
          const p = extent('head', 'face', midAt((eyeUp + mouthUp) / 2, 0.05).addScaledVector(o, s), F, 0.012);
          return p ? p.dot(F) : null;
        };
        const blushP = extent('head', 'face', cheekQ, F, 0.012);
        const dIn = faceDepth(0.022), dOut = faceDepth(0.056);
        const blush = {
          p: blushP || cheek,
          tilt: dIn !== null && dOut !== null ? Math.max(0, Math.min(0.9, Math.atan2(dIn - dOut, 0.034))) : 0.35,
          onFace: !!blushP,
        };
        face.side[side] = {eye, cheek, ear, blush};
      }
      face.headTop = extent('head', 'head', eyeMid.clone().addScaledVector(F, -0.03), U, 0.035) || eyeMid.clone().addScaledVector(U, 0.12);

      // ---- 胸前（上胸骨静止坐标）----
      const chestAnchor = node('upperChest') ? 'upperChest' : 'chest';
      const cO = bonePos[chestAnchor];
      let bust = null;
      for (let up = -0.16; up <= 0.1; up += 0.01) {
        for (const s of [0.045, -0.045]) {
          const q = U.clone().multiplyScalar(up).addScaledVector(L, s);
          const p = extent(chestAnchor, 'torso', q, F, 0.02);
          if (p && (!bust || p.dot(F) > bust.dot(F))) bust = p;
        }
      }
      bust = bust || F.clone().multiplyScalar(0.1);
      const bustUp = bust.dot(U);
      const frontAt = (s, up) => {
        const q = U.clone().multiplyScalar(up).addScaledVector(L, s);
        return extent(chestAnchor, 'torso', q, F, 0.025) || q.clone().addScaledVector(F, bust.dot(F));
      };
      const chest = {
        anchor: chestAnchor,
        bust,
        sternum: frontAt(0, bustUp + 0.075),
        underBust: frontAt(0, bustUp - 0.065),
        midline: frontAt(0, bustUp + 0.03),
        frontAt,
      };

      // ---- 肚子和腰侧（胯骨静止坐标）----
      const belly = extent('spine', 'hips', V(), F, 0.03) || F.clone().multiplyScalar(0.09);
      const hip = {};
      for (const side of ['L', 'R']) {
        const o = sideVec(side);
        const q = U.clone().multiplyScalar(0.03);
        hip[side] = extent('hips', 'hips', q, o, 0.035) || o.clone().multiplyScalar(0.14);
      }

      // ---- 手上的接触点（手骨静止坐标，此时手骨的朝向就是模型空间的朝向）----
      const hands = {};
      for (const side of ['L', 'R']) {
        const p = side === 'L' ? 'left' : 'right';
        const o = sideVec(side);
        const wrist = bonePos[p + 'Hand'];
        const mid = bonePos[p + 'MiddleProximal'] || wrist.clone().addScaledVector(o, 0.08);
        const idxP = bonePos[p + 'IndexProximal'] || mid;
        const idxI = bonePos[p + 'IndexIntermediate'] || idxP.clone().addScaledVector(o, 0.03);
        const idxD = bonePos[p + 'IndexDistal'] || idxI.clone().addScaledVector(o, 0.02);
        const distalLen = idxD.distanceTo(idxI) * 0.9;
        hands[side] = {
          wrist: V(),
          palm: mid.clone().sub(wrist).multiplyScalar(0.55).addScaledVector(U, -0.014),
          knuckle: mid.clone().sub(wrist).addScaledVector(U, 0.008).addScaledVector(o, 0.01),
          indexMid: idxI.clone().sub(wrist).addScaledVector(U, -0.006),
          indexTip: idxD.clone().sub(wrist).addScaledVector(o, distalLen),
        };
      }

      restorePose(saved);
      h.update();
      vrm.scene.updateMatrixWorld(true);
      const info = {axes, verts, bonePos, face, chest, belly, hip, hands, sideVec};
      cache.set(vrm, info);
      return info;
    }

    // ---- 小工具 ----
    function bodyVec(info, side, a) {
      const {U, F} = info.axes;
      return info.sideVec(side).multiplyScalar(a[0]).addScaledVector(U, a[1]).addScaledVector(F, a[2]);
    }
    const D2R = Math.PI / 180, R2D = 180 / Math.PI;
    /** 角度换到 (-180, 180] */
    const wrapDeg = a => ((a + 180) % 360 + 360) % 360 - 180;

    const DEPTH_GROUPS = {
      face: v => v.kind !== 'hair' && (v.bone === 'head' || v.bone === 'jaw' || v.bone === 'leftEye' || v.bone === 'rightEye'),
      torso: v => v.kind !== 'hair' && !v.soft && ['chest', 'upperChest', 'spine', 'neck'].includes(v.bone),
      hips: v => v.kind !== 'hair' && !v.soft && ['hips', 'spine', 'leftUpperLeg', 'rightUpperLeg'].includes(v.bone),
    };

    /** 某只手（withForearm 时连前臂）的顶点，按模型缓存；stride 隔几个取一个（推开手时不用每个顶点都查） */
    function armVerts(info, side, withForearm, stride = 1) {
      const key = side + (withForearm ? 'F' : 'H') + stride;
      info.armVertCache = info.armVertCache || {};
      if (!info.armVertCache[key]) {
        const prefix = side === 'L' ? 'left' : 'right';
        const parts = withForearm ? '(LowerArm|Hand|Thumb|Index|Middle|Ring|Little)' : '(Hand|Thumb|Index|Middle|Ring|Little)';
        const re = new RegExp('^' + prefix + parts);
        info.armVertCache[key] = info.verts.filter(v => v.bone && re.test(v.bone)).filter((_, i) => i % stride === 0);
      }
      return info.armVertCache[key];
    }

    /**
     * 某类表面（DEPTH_GROUPS）的顶点按骨骼分组，每组在骨骼自己的静止坐标里建一张空间格子表（按模型缓存）。
     * 表面顶点跟着骨骼刚体运动，所以查的时候把手上的点换到骨骼坐标里去查就行，不用每次把所有表面顶点都变换一遍。
     */
    function boneGrids(info, group, cell) {
      const key = group + cell;
      info.boneGridCache = info.boneGridCache || {};
      if (info.boneGridCache[key]) return info.boneGridCache[key];
      const byBone = new Map();
      for (const v of info.verts) {
        if (!v.n || !DEPTH_GROUPS[group](v)) continue;
        let list = byBone.get(v.bone);
        if (!list) byBone.set(v.bone, list = []);
        list.push(v);
      }
      const grids = [];
      for (const [bone, verts] of byBone) {
        const rest = info.bonePos[bone];
        if (!rest) continue;
        const grid = new Map();
        const lo = V(1e9, 1e9, 1e9), hi = V(-1e9, -1e9, -1e9);
        for (const v of verts) {
          const local = v.p.clone().sub(rest);
          lo.min(local); hi.max(local);
          const k = cellKey(local, cell);
          let c = grid.get(k);
          if (!c) grid.set(k, c = []);
          c.push(local, v.n);
        }
        grids.push({bone, grid, lo: lo.subScalar(cell), hi: hi.addScalar(cell)});
      }
      return (info.boneGridCache[key] = grids);
    }
    const cellKey = (p, cell) => ((Math.floor(p.x / cell) + 512) * 1024 + Math.floor(p.y / cell) + 512) * 1024 + Math.floor(p.z / cell) + 512;

    /**
     * 手（withForearm 时连前臂）扎进几类表面多深：手上的点换到每根相关骨骼的静止坐标里，找 radius 以内最近的
     * 表面顶点，在它法线的里侧就算扎进去（归一化骨骼静止时没有旋转，位置 = 骨骼旋转 ×（静止位置 − 骨骼静止位置）+ 骨骼当前位置）。
     * 返回最深的深度（米）和往外推的方向（扎进去的点所在表面法线、按深度加权平均，模型空间）。
     */
    function armPenetration(vrm, info, side, groups, withForearm, radius, stride = 1) {
      const h = vrm.humanoid;
      const pose = name => {
        const n = h.getNormalizedBoneNode(name);
        return n ? {q: nativeQuat(vrm, n), p: nativePos(vrm, n), rest: info.bonePos[name]} : null;
      };
      const armPose = new Map();
      const pts = [];
      for (const v of armVerts(info, side, withForearm, stride)) {
        let x = armPose.get(v.bone);
        if (x === undefined) armPose.set(v.bone, x = pose(v.bone));
        if (x) pts.push(v.p.clone().sub(x.rest).applyQuaternion(x.q).add(x.p));
      }
      if (!pts.length) return {depth: 0, dir: null};
      // 相关骨骼当前的姿势（逆旋转先算好）
      const grids = [];
      for (const group of groups) {
        for (const g of boneGrids(info, group, radius)) {
          const x = pose(g.bone);
          if (x) grids.push({g, x, inv: x.q.clone().invert()});
        }
      }
      let depth = 0;
      const dir = V(), local = V(), d = V(), probe = V();
      for (const p of pts) {
        // 所有相关骨骼的表面里离这个点最近的顶点（只按某一根骨骼找，在两块网格接缝处会误判）
        let best = radius * radius, inside = 0, bn = null, bq = null;
        for (const {g, x, inv} of grids) {
          local.copy(p).sub(x.p).applyQuaternion(inv);
          if (local.x < g.lo.x || local.y < g.lo.y || local.z < g.lo.z || local.x > g.hi.x || local.y > g.hi.y || local.z > g.hi.z) continue;
          for (let dx = -1; dx <= 1; dx++) for (let dy = -1; dy <= 1; dy++) for (let dz = -1; dz <= 1; dz++) {
            probe.set(local.x + dx * radius, local.y + dy * radius, local.z + dz * radius);
            const c = g.grid.get(cellKey(probe, radius));
            if (!c) continue;
            for (let j = 0; j < c.length; j += 2) {
              const ds = d.subVectors(local, c[j]).lengthSq();
              if (ds < best) { best = ds; inside = -d.dot(c[j + 1]); bn = c[j + 1]; bq = x.q; }
            }
          }
        }
        if (!bn || inside <= 0) continue;
        if (inside > depth) depth = inside;
        dir.addScaledVector(bn.clone().applyQuaternion(bq), inside);
      }
      return {depth, dir: dir.lengthSq() > 1e-12 ? dir.normalize() : null};
    }

    /** 目标点：锚点骨骼当前的位置/朝向 × 静止坐标里的表面点 + 偏移。 */
    function armTarget(vrm, info, side, spec) {
      const h = vrm.humanoid;
      const sidePrefix = side === 'L' ? 'left' : 'right';
      const anchorOf = {
        free: sidePrefix + 'UpperArm',
        chin: 'head', mouth: 'head', cheek: 'head', eye: 'head', forehead: 'head', ear: 'head', headTop: 'head',
        chest: info.chest.anchor, sternum: info.chest.anchor, underBust: info.chest.anchor, midline: info.chest.anchor,
        belly: 'spine', hip: 'hips',
      };
      const at = spec.at || 'free';
      const anchor = anchorOf[at];
      const f = info.face, c = info.chest;
      const local = {
        free: V(), chin: f.chin, mouth: f.mouth, forehead: f.forehead, headTop: f.headTop,
        cheek: f.side[side].cheek, eye: f.side[side].eye, ear: f.side[side].ear,
        chest: c.bust, sternum: c.sternum, underBust: c.underBust, midline: c.midline,
        belly: info.belly, hip: info.hip[side],
      }[at];
      const n = h.getNormalizedBoneNode(anchor);
      const q = nativeQuat(vrm, n);
      const origin = nativePos(vrm, n);
      // 自由目标按上胸的朝向摆，跟着身体前倾；其余跟着锚点骨骼
      const frameQ = at === 'free' ? nativeQuat(vrm, h.getNormalizedBoneNode(info.chest.anchor)) : q;
      const offset = bodyVec(info, side, spec.off || [0, 0, 0]).applyQuaternion(frameQ);
      return {point: local.clone().applyQuaternion(q).add(origin).add(offset), frameQ};
    }

    // ---- 手臂的关节角度 ----
    // 小维尼的手臂是按“往下、往前、弯肘、拧”这几个角度摆的，伸手、收手时这几个角度平滑地变，
    // 所以走的是关节自然转动的路线。这里一样：待机和动作首尾的骨骼旋转先换算成关节角度，在角度里插值，
    // 再换回骨骼旋转。换算是精确可逆的；换不尽的一点（待机动作里前臂的侧向弯）记成余量，跟着权重过渡。
    const ARM_KEYS = ['elev', 'azim', 'twist', 'elbow', 'pron', 'roll', 'flex', 'dev'];
    // 上臂抬起、往前和弯肘一起先走（往前抬，不往侧面张），上臂往里拧（把前臂收到身前）后到，手腕最后
    const ARM_GROUP = {elev: 'lift', azim: 'lift', elbow: 'lift', twist: 'turn', pron: 'hand', roll: 'hand', flex: 'hand', dev: 'hand'};

    /** 换算要用的轴，都在各自骨骼静止时的本地坐标里（归一化骨骼静止时没有旋转，就是模型空间的方向）。 */
    function armFrame(vrm, info, side) {
      const h = vrm.humanoid;
      const p = side === 'L' ? 'left' : 'right';
      const node = n => h.getNormalizedBoneNode(p + n);
      const o = info.sideVec(side), {U, F} = info.axes;
      const upper = node('UpperArm'), lower = node('LowerArm'), hand = node('Hand'), mid = node('MiddleProximal');
      const vU = lower.position.clone().normalize();
      const vL = hand.position.clone().normalize();
      const a1 = (mid ? mid.position.clone() : o.clone()).normalize();
      const a2 = V().crossVectors(a1, U.clone().negate()).normalize();
      const a3 = V().crossVectors(a1, a2).normalize();
      const B = new THREE.Matrix4().makeBasis(a1, a2, a3);
      return {
        side, o, U, F, vU, vL, hinge: V().crossVectors(vU, F).normalize(), B, Bt: B.clone().transpose(),
        // 左右手镜像：绕手臂自身轴的转动方向相反
        s: side === 'L' ? 1 : -1,
        upper, lower, hand,
      };
    }

    /** 关节角度 → 上臂、前臂、手的本地旋转 */
    function armQuats(fr, p) {
      const e = p.elev * D2R, a = p.azim * D2R;
      const d = fr.o.clone().multiplyScalar(Math.cos(e) * Math.cos(a))
        .addScaledVector(fr.F, Math.cos(e) * Math.sin(a)).addScaledVector(fr.U, -Math.sin(e)).normalize();
      const upper = Q().setFromAxisAngle(d, fr.s * p.twist * D2R).multiply(Q().setFromUnitVectors(fr.vU, d));
      const lower = Q().setFromAxisAngle(fr.hinge, p.elbow * D2R).multiply(Q().setFromAxisAngle(fr.vL, fr.s * p.pron * D2R));
      const m = new THREE.Matrix4().makeRotationFromEuler(new THREE.Euler(fr.s * p.roll * D2R, p.flex * D2R, fr.s * p.dev * D2R, 'XYZ'));
      const hand = Q().setFromRotationMatrix(fr.B.clone().multiply(m).multiply(fr.Bt));
      return {upper, lower, hand};
    }

    /** 骨骼本地旋转 → 关节角度，外加换不尽的余量（armQuats(p) × 余量 = 原来的旋转） */
    function armParams(fr, q) {
      const d = fr.vU.clone().applyQuaternion(q.upper);
      const elev = Math.asin(Math.max(-1, Math.min(1, -d.dot(fr.U)))) * R2D;
      const azim = Math.atan2(d.dot(fr.F), d.dot(fr.o)) * R2D;
      const tw = q.upper.clone().multiply(Q().setFromUnitVectors(fr.vU, d).invert());
      const twist = fr.s * wrapDeg(2 * Math.atan2(V(tw.x, tw.y, tw.z).dot(d), tw.w) * R2D);
      const f = fr.vL.clone().applyQuaternion(q.lower);
      const elbow = Math.atan2(V().crossVectors(fr.vL, f).dot(fr.hinge), fr.vL.dot(f)) * R2D;
      const rest = Q().setFromAxisAngle(fr.hinge, elbow * D2R).invert().multiply(q.lower);
      const pron = fr.s * wrapDeg(2 * Math.atan2(V(rest.x, rest.y, rest.z).dot(fr.vL), rest.w) * R2D);
      const m = fr.Bt.clone().multiply(new THREE.Matrix4().makeRotationFromQuaternion(q.hand)).multiply(fr.B);
      const eu = new THREE.Euler().setFromRotationMatrix(m, 'XYZ');
      const p = {elev, azim, twist, elbow, pron, roll: fr.s * eu.x * R2D, flex: eu.y * R2D, dev: fr.s * eu.z * R2D};
      const back = armQuats(fr, p);
      const res = {
        upper: back.upper.invert().multiply(q.upper),
        lower: back.lower.invert().multiply(q.lower),
        hand: back.hand.invert().multiply(q.hand),
      };
      return {p, res};
    }

    /**
     * 两组关节角度之间按 w 插值，写到上臂、前臂、手上（再加 add）。
     * 上臂往里拧（前臂收到身前）放在后面，往外拧（前臂翻到头侧、腰侧）放在前面：
     * 不然手去耳边的时候，前臂还没翻出去就抬起来了，会从脸前面横着扫过去。
     */
    function mixArm(fr, from, to, w, add) {
      const inward = clamp01((wrapDeg(to.p.twist - from.p.twist) + 10) / 20);
      const twistW = w.lift * (1 - inward) + w.turn * inward;
      const p = {};
      for (const key of ARM_KEYS) {
        const k = key === 'twist' ? twistW : w[ARM_GROUP[key]];
        p[key] = from.p[key] + wrapDeg(to.p[key] - from.p[key]) * k + ((add && add[key]) || 0);
      }
      // 胳膊从肩膀以下举过肩（或反过来）时，人是从斜前方举上去的，不会先平伸到正侧面再往上，
      // 那样中途像摆了个 T 字：举到一半时把上臂往前带，最多带到斜前方 40 度；
      // 手肘也先弯起来（拳头贴着胸前往上提，再伸直），不然中途两条胳膊直直地平伸在前面
      const lo = Math.max(from.p.elev, to.p.elev), hi = Math.min(from.p.elev, to.p.elev);
      if (lo > 10 && hi < 0) {
        const span = clamp01((lo - hi - 60) / 40);
        const mid = span * Math.sin(Math.PI * clamp01(w.lift));
        p.azim += Math.max(0, 40 - p.azim) * mid;
        p.elbow += 45 * mid;
      }
      const q = armQuats(fr, p);
      fr.upper.quaternion.copy(q.upper.multiply(from.res.upper.clone().slerp(to.res.upper, w.lift)));
      fr.lower.quaternion.copy(q.lower.multiply(from.res.lower.clone().slerp(to.res.lower, w.lift)));
      fr.hand.quaternion.copy(q.hand.multiply(from.res.hand.clone().slerp(to.res.hand, w.hand)));
    }

    /** 片段开头在待机姿势停多久（秒），和 vrm_viewer.html 里的 GESTURE_FADE 一样长 */
    const LEAD_IN = 0.2;

    /** 待机动作 0 秒时的姿势（没有待机动作时用 T 姿势）。动作从这里开始、回到这里结束。 */
    function idleBase(vrm, baseClip) {
      const h = vrm.humanoid;
      if (!baseClip) {
        h.resetNormalizedPose();
        return savePose(vrm);
      }
      const mixer = new THREE.AnimationMixer(vrm.scene);
      mixer.clipAction(baseClip).play();
      mixer.setTime(0);
      // 停掉混合器会把骨骼还原，所以先把这一帧的姿势记下来
      const base = savePose(vrm);
      mixer.stopAllAction();
      mixer.uncacheRoot(vrm.scene);
      return base;
    }

    // ---------- 动作捕捉片段 ----------

    /** 这些骨骼的本地旋转（还有胯的位置）记成一个姿势 */
    function capturePose(nodes, hips) {
      return {q: nodes.map(n => n.quaternion.clone()), p: hips ? hips.position.clone() : null};
    }
    function applyPose(nodes, hips, pose) {
      nodes.forEach((n, i) => n.quaternion.copy(pose.q[i]));
      if (hips && pose.p) hips.position.copy(pose.p);
    }

    /** 某个姿势里一条手臂的关节角度 */
    function armOfPose(fr, nodes, pose) {
      const at = n => pose.q[nodes.indexOf(n)].clone();
      return armParams(fr, {upper: at(fr.upper), lower: at(fr.lower), hand: at(fr.hand)});
    }

    /** 骨骼的朝向改成某个模型空间朝向（父骨骼的世界矩阵要是新的） */
    function setNativeQuat(vrm, node, q) {
      node.quaternion.copy(nativeQuat(vrm, node.parent).invert().multiply(q));
      node.updateMatrixWorld(true);
    }

    /**
     * 把手上 grip 这一点挪到 target：两节骨骼解析 IK，但只做最小的转动——手肘往哪边弯、手的朝向都沿用动作原样，
     * 所以动作的味道不变，只是手的位置对上了她的身材。
     */
    function nudgeArm(vrm, fr, gripLocal, target) {
      const S = nativePos(vrm, fr.upper), E = nativePos(vrm, fr.lower), W = nativePos(vrm, fr.hand);
      const handQ = nativeQuat(vrm, fr.hand);
      const wrist = target.clone().sub(gripLocal.clone().applyQuaternion(handQ));
      const a = E.distanceTo(S), b = W.distanceTo(E);
      const toW = wrist.clone().sub(S);
      const d = Math.min(Math.max(toW.length(), Math.abs(a - b) + 1e-3), a + b - 1e-4);
      const dir = toW.normalize();
      let pole = E.clone().sub(S);
      pole.addScaledVector(dir, -pole.dot(dir));
      if (pole.lengthSq() < 1e-10) return;
      pole.normalize();
      const cosA = Math.min(1, Math.max(-1, (a * a + d * d - b * b) / (2 * a * d)));
      const E2 = S.clone().addScaledVector(dir, a * cosA).addScaledVector(pole, a * Math.sqrt(1 - cosA * cosA));
      const W2 = S.clone().addScaledVector(dir, d);
      const upperQ = nativeQuat(vrm, fr.upper), lowerQ = nativeQuat(vrm, fr.lower);
      const turnUpper = Q().setFromUnitVectors(E.clone().sub(S).normalize(), E2.clone().sub(S).normalize());
      setNativeQuat(vrm, fr.upper, turnUpper.clone().multiply(upperQ));
      const fore = W.clone().sub(E).normalize().applyQuaternion(turnUpper);
      const turnLower = Q().setFromUnitVectors(fore, W2.clone().sub(E2).normalize());
      setNativeQuat(vrm, fr.lower, turnLower.multiply(turnUpper).multiply(lowerQ));
      setNativeQuat(vrm, fr.hand, handQ);
    }

    /** 按时间平滑一串数（前后各 r 帧的三角窗），手贴上去、推出来不会一帧一帧地跳 */
    function smoothSeries(values, r) {
      return values.map((_, i) => {
        let sum = 0, wsum = 0;
        for (let k = -r; k <= r; k++) {
          const j = i + k;
          if (j < 0 || j >= values.length) continue;
          const w = r + 1 - Math.abs(k);
          sum += values[j] * w;
          wsum += w;
        }
        return sum / wsum;
      });
    }

    /**
     * 两个姿势之间按权重混合：手臂在关节角度里插值（抬上臂、往前、弯肘先走，往里拧后到、往外拧先到，手腕最后），
     * 其余骨骼直接按 w.lift 插值（身体、头、腿的差别小），手指按 w.hand。结果直接写到骨骼上。
     */
    function blendPoses(vrm, nodes, hips, frames, fingerNodes, a, b, w, wSide) {
      nodes.forEach((n, i) => n.quaternion.copy(a.q[i]).slerp(b.q[i], w.lift));
      if (hips && a.p && b.p) hips.position.copy(a.p).lerp(b.p, w.lift);
      for (const side of ['L', 'R']) {
        const fr = frames[side];
        const ws = (wSide && wSide[side]) || w;
        mixArm(fr, armOfPose(fr, nodes, a), armOfPose(fr, nodes, b), ws, null);
        for (const n of fingerNodes[side]) {
          const i = nodes.indexOf(n);
          n.quaternion.copy(a.q[i]).slerp(b.q[i], ws.hand);
        }
      }
    }

    /**
     * 某个姿势里两只手挨得很近（抱臂、交叉、合十）时，过渡要错开先后，不然两条前臂会互相穿过去：
     * 返回靠前（压在外面）的那只手是哪边；离得远就返回 null。
     */
    function frontHand(vrm, info, nodes, hips, frames, pose) {
      applyPose(nodes, hips, pose);
      (vrm.humanoid.normalizedHumanBonesRoot || vrm.scene).updateMatrixWorld(true);
      const l = nativePos(vrm, frames.L.hand), r = nativePos(vrm, frames.R.hand);
      if (l.distanceTo(r) > 0.2) return null;
      return l.dot(info.axes.F) > r.dot(info.axes.F) ? 'L' : 'R';
    }
    /** 从 a 到 b 的过渡里两只手各自的权重：first 那只先走完前七成，另一只晚三成开始 */
    function staggered(t, a, b, first) {
      if (!first) return null;
      const early = K.arrive(t, a, a + 0.7 * (b - a)), late = K.arrive(t, a + 0.3 * (b - a), b);
      return first === 'L' ? {L: early, R: late} : {L: late, R: early};
    }

    /** 两个姿势差多少：手臂关节角度里最大的那个变化（度），用来定过渡要多长 */
    function poseDistance(frames, nodes, a, b) {
      let most = 0;
      for (const side of ['L', 'R']) {
        const pa = armOfPose(frames[side], nodes, a).p, pb = armOfPose(frames[side], nodes, b).p;
        for (const key of ['elev', 'azim', 'twist', 'elbow']) most = Math.max(most, Math.abs(wrapDeg(pb[key] - pa[key])));
      }
      return most;
    }

    /**
     * 动作捕捉片段 → 这个模型专用的动画片段（异步）。src 是 createVRMAnimationClip 生成的源片段（已经按标准人形骨骼
     * 重定向到这个模型），baseClip 是待机动作。opts.yieldEvery（毫秒）：在页面里生成时每做这么久就让出一次主线程，
     * 画面照常刷新，不会卡一下。
     */
    async function buildMocapClip(vrm, name, src, baseClip, opts = {}) {
      const def = M[name];
      if (!def || !src || !vrm?.humanoid) return null;
      const info = analyze(vrm);
      const h = vrm.humanoid;
      let saved = savePose(vrm);
      const nodes = Object.keys(h.humanBones).map(n => h.getNormalizedBoneNode(n)).filter(Boolean);
      const hips = h.getNormalizedBoneNode('hips');
      const rigRoot = h.normalizedHumanBonesRoot || vrm.scene;
      // 让出主线程前把骨骼恢复原样（让出期间页面照常播放待机动作），回来后每一步都会重新摆好姿势
      const yieldEvery = opts.yieldEvery || 0;
      let sliceStart = performance.now();
      const breathe = async () => {
        if (!yieldEvery || performance.now() - sliceStart < yieldEvery) return;
        restorePose(saved);
        rigRoot.updateMatrixWorld(true);
        await new Promise(resolve => {
          const channel = new MessageChannel();
          channel.port1.onmessage = () => resolve();
          channel.port2.postMessage(0);
        });
        // 让出的这会儿她可能换了动作：记下现在的姿势，下次让出时放回的就是它，不是一开始那个
        saved = savePose(vrm);
        sliceStart = performance.now();
      };
      const frames = {L: armFrame(vrm, info, 'L'), R: armFrame(vrm, info, 'R')};
      const fingerNodes = {};
      for (const side of ['L', 'R']) {
        const p = side === 'L' ? 'left' : 'right';
        fingerNodes[side] = FINGERS.flatMap(f => FINGER_JOINTS[f].map(j => h.getNormalizedBoneNode(p + f + j))).filter(Boolean);
      }
      const fps = 30;

      // 1. 待机 0 秒的姿势，和源动作截取的那一段，逐帧记下来
      const baseMap = idleBase(vrm, baseClip);
      restorePose(baseMap);
      const base = capturePose(nodes, hips);
      // 站着：腿和脚用她自己的站姿，不用动捕演员岔开腿的站法（opts.planter 见 stand-motion.js）
      const plant = opts.planter ? opts.planter(vrm) : null;
      const mixer = new THREE.AnimationMixer(vrm.scene);
      mixer.clipAction(src).play();
      const from = Math.max(0, def.from || 0);
      const to = Math.min(def.to ?? src.duration, src.duration - 1e-3);
      const motion = [];
      let raw = null;
      const lowerBody = new Set(['hips', 'leftUpperLeg', 'rightUpperLeg', 'leftLowerLeg', 'rightLowerLeg', 'leftFoot', 'rightFoot', 'leftToes', 'rightToes']
        .map(n => h.getNormalizedBoneNode(n)).filter(Boolean));
      for (let r = 0; r < (def.repeat || 1); r++) {
        // 接着放下一遍时跳过和上一遍末尾重合的第一帧
        for (let t = from + (r > 0 ? 1 / fps : 0); t <= to + 1e-6; t += 1 / fps) {
          await breathe();
          // 混合器只写变了的骨骼：先放回上一帧的原样，不然没变的骨骼会把下面改过的再改一遍
          if (raw) applyPose(nodes, hips, raw);
          mixer.setTime(t);
          raw = capturePose(nodes, hips);
          if (opts.seat) sitDown(nodes, hips, h.getNormalizedBoneNode('spine'), base, lowerBody);
          else plant?.();
          motion.push(capturePose(nodes, hips));
        }
      }
      mixer.stopAllAction();
      mixer.uncacheRoot(vrm.scene);

      // 2. 先把整段排好（停一下 → 在关节角度里过渡到第一帧 → 动作 → 柔缓过渡回待机），每帧一个姿势
      const first = motion[0], last = motion[motion.length - 1];
      const bridgeIn = d => Math.min(0.85, Math.max(0.32, 0.28 + d / 210));
      const bridgeOut = d => Math.min(1.15, Math.max(0.52, 0.44 + d / 160));
      const inDur = def.inDur ?? bridgeIn(poseDistance(frames, nodes, base, first));
      const outDur = def.outDur ?? bridgeOut(poseDistance(frames, nodes, last, base));
      const total = LEAD_IN + inDur + (motion.length - 1) / fps + outDur;
      const count = Math.round(total * fps) + 1;
      const motionStart = LEAD_IN + inDur, motionEnd = motionStart + (motion.length - 1) / fps;
      await breathe();
      // 两手挨着时：进来时靠后（贴身）的那只先到，出去时靠前（压在外面）的那只先走
      const frontIn = frontHand(vrm, info, nodes, hips, frames, first);
      const frontOut = frontHand(vrm, info, nodes, hips, frames, last);
      const backIn = frontIn ? (frontIn === 'L' ? 'R' : 'L') : null;
      const times = [];
      const seq = [];
      for (let i = 0; i < count; i++) {
        await breathe();
        const t = i === count - 1 ? total : i / fps;
        times.push(t);
        if (t <= LEAD_IN) {
          seq.push(base);
        } else if (t < motionStart) {
          blendPoses(vrm, nodes, hips, frames, fingerNodes, base, first, K.arrive(t, LEAD_IN, motionStart),
            staggered(t, LEAD_IN, motionStart, backIn));
          seq.push(capturePose(nodes, hips));
        } else if (t <= motionEnd) {
          seq.push(motion[Math.min(motion.length - 1, Math.round((t - motionStart) * fps))]);
        } else {
          blendPoses(vrm, nodes, hips, frames, fingerNodes, last, base, K.arrive(t, motionEnd, total),
            staggered(t, motionEnd, total, frontOut));
          seq.push(capturePose(nodes, hips));
        }
      }

      if (opts.seat) await restIdleHands(vrm, info, nodes, hips, frames, base, seq, opts.seat, breathe);

      // 3. 手要贴住的地方：离得近了就吸过去（权重按时间平滑）；再把手扎进脸、身体、胯和大腿的帧往外推。
      //    过渡段也一起查：动捕第一帧的手要是插在腿里，过渡过去的路上也是插着的
      const corrections = seq.map(() => ({L: null, R: null}));
      for (const touch of def.touch || []) {
        const fr = frames[touch.side];
        const grip = info.hands[touch.side][touch.grip || 'palm'];
        const raw = [], targets = [];
        for (const pose of seq) {
          await breathe();
          applyPose(nodes, hips, pose);
          rigRoot.updateMatrixWorld(true);
          const P = nativePos(vrm, fr.hand).add(grip.clone().applyQuaternion(nativeQuat(vrm, fr.hand)));
          const {point} = armTarget(vrm, info, touch.side, {at: touch.at, off: touch.off || [0, 0, 0]});
          const dist = P.distanceTo(point);
          raw.push(1 - smooth(clamp01((dist - touch.near) / (touch.far - touch.near))));
          targets.push({P, point});
        }
        smoothSeries(raw, 4).forEach((w, i) => {
          if (w < 0.01) return;
          corrections[i][touch.side] = {grip, target: targets[i].P.clone().lerp(targets[i].point, w)};
        });
      }
      const pushes = await keepOut(vrm, info, nodes, hips, frames, seq, corrections, breathe);

      if (opts.seat) await keepAboveDesk(vrm, info, nodes, hips, frames, fingerNodes, seq, corrections, pushes, opts.seat, breathe);

      // 4. 逐帧摆好（加上贴合和推开），记成轨道
      const values = new Map(nodes.map(n => [n, []]));
      const hipsValues = [];
      for (let i = 0; i < count; i++) {
        await breathe();
        applyPose(nodes, hips, seq[i]);
        const fix = corrections[i], push = pushes[i];
        if (fix.L || fix.R || push.L || push.R) {
          rigRoot.updateMatrixWorld(true);
          for (const side of ['L', 'R']) {
            const c = fix[side], o = push[side];
            if (!c && !o) continue;
            const fr = frames[side];
            const grip = c ? c.grip : info.hands[side].palm;
            const P = nativePos(vrm, fr.hand).add(grip.clone().applyQuaternion(nativeQuat(vrm, fr.hand)));
            const target = (c ? c.target.clone() : P).add(o || V());
            nudgeArm(vrm, fr, grip, target);
          }
        }
        for (const n of nodes) {
          const q = n.quaternion;
          values.get(n).push(q.x, q.y, q.z, q.w);
        }
        if (hips) hipsValues.push(hips.position.x, hips.position.y, hips.position.z);
      }

      const tracks = nodes.map(n => new THREE.QuaternionKeyframeTrack(n.name + '.quaternion', times.slice(), values.get(n)));
      if (hips) tracks.push(new THREE.VectorKeyframeTrack(hips.name + '.position', times.slice(), hipsValues));
      restorePose(saved);
      vrm.scene.updateMatrixWorld(true);
      const clip = new THREE.AnimationClip('g:' + name, total, tracks);
      // 原片里的时刻加上这个数，就是这个片段里的时刻（击掌要用）
      clip.userData = {shift: motionStart - from};
      return clip;
    }

    /** 坐着做：髋和腿用坐姿的，上半身照动作来。原来髋带着上半身转过去的角度交给腰，朝向才不变。 */
    function sitDown(nodes, hips, spine, base, lowerBody) {
      const at = nodes.indexOf(hips);
      if (hips && spine && at >= 0) spine.quaternion.premultiply(hips.quaternion).premultiply(base.q[at].clone().invert());
      nodes.forEach((n, i) => { if (lowerBody.has(n)) n.quaternion.copy(base.q[i]); });
      if (hips && base.p) hips.position.copy(base.p);
    }

    /**
     * 站着时垂在身侧的那只手，坐着时就搁在桌上（照坐姿待机的样子），不是悬在半空。
     * 手越低越听坐姿的，抬到桌面以上十几厘米就完全照动作来；按时间平滑，来去都不突然。
     */
    async function restIdleHands(vrm, info, nodes, hips, frames, base, seq, seat, breathe) {
      const {U} = info.axes, rigRoot = vrm.humanoid.normalizedHumanBonesRoot || vrm.scene;
      for (const side of ['L', 'R']) {
        const p = side === 'L' ? 'left' : 'right';
        const arm = nodes.map((n, i) => i).filter(i => Object.keys(vrm.humanoid.humanBones)
          .some(name => name.startsWith(p) && !/Leg|Foot|Toes|Eye/.test(name) && vrm.humanoid.getNormalizedBoneNode(name) === nodes[i]));
        const raw = [];
        for (const pose of seq) {
          await breathe();
          applyPose(nodes, hips, pose);
          rigRoot.updateMatrixWorld(true);
          raw.push(1 - smooth(clamp01((nativePos(vrm, frames[side].hand).dot(U) - seat.desk - 0.03) / 0.14)));
        }
        const wide = raw.map((_, i) => Math.max(...raw.slice(Math.max(0, i - 3), i + 4)));
        smoothSeries(wide, 9).forEach((w, i) => {
          if (w < 1e-3) return;
          const pose = {q: seq[i].q.slice(), p: seq[i].p};
          for (const j of arm) pose.q[j] = pose.q[j].clone().slerp(base.q[j], w);
          seq[i] = pose;
        });
      }
    }

    /** 坐在桌前：手上最低的一点低过桌面的帧，把整只手抬上来（抬多少按时间平滑，手指有厚度所以多留一点）。 */
    async function keepAboveDesk(vrm, info, nodes, hips, frames, fingerNodes, seq, corrections, pushes, seat, breathe) {
      const {U} = info.axes, rigRoot = vrm.humanoid.normalizedHumanBonesRoot || vrm.scene;
      const lifts = {L: [], R: []};
      // 坐姿待机时手就贴着桌面：以那时候的高度为准，不重复抬
      const lowest = side => Math.min(...[frames[side].hand, ...fingerNodes[side]].map(n => nativePos(vrm, n).dot(U)));
      applyPose(nodes, hips, seq[0]);
      rigRoot.updateMatrixWorld(true);
      const floor = {L: Math.min(lowest('L'), seat.desk + 0.014), R: Math.min(lowest('R'), seat.desk + 0.014)};
      for (let i = 0; i < seq.length; i++) {
        await breathe();
        applyPose(nodes, hips, seq[i]);
        rigRoot.updateMatrixWorld(true);
        for (const side of ['L', 'R']) {
          const pushed = pushes[i][side] ? pushes[i][side].dot(U) : 0;
          lifts[side].push(Math.max(0, floor[side] - lowest(side) - Math.min(0, pushed)));
        }
      }
      for (const side of ['L', 'R']) {
        // 先取前后几帧里最大的再平滑：保证平滑完也不低于需要的量
        const raw = lifts[side], wide = raw.map((_, i) => Math.max(...raw.slice(Math.max(0, i - 5), i + 6)));
        smoothSeries(wide, 5).forEach((v, i) => {
          if (v < 1e-4) return;
          pushes[i][side] = (pushes[i][side] ? pushes[i][side].clone() : V()).addScaledVector(U, v);
        });
      }
    }

    /**
     * 动作里手扎进脸、身体、胯和大腿的帧：算出每帧要把手往外推多少，推的量按时间平滑。
     * 动捕演员的胳膊是贴着自己身体垂下来的，动漫模型胯宽、裙子蓬，照搬下来手和前臂就会插进腰里、腿里。
     * 只查离得近的部位：手掌离脸 22 厘米以内才查脸；手腕离躯干中线 35 厘米以内才查身体（连前臂一起）。
     * 每帧最多推三次（推完再量），方向是扎进去的那些点所在表面的法线。
     * 返回每帧 {L, R} 的推移向量（模型空间，米），不用推的是 null。
     */
    async function keepOut(vrm, info, nodes, hips, frames, motion, corrections, breathe) {
      const h = vrm.humanoid;
      const root = h.normalizedHumanBonesRoot || vrm.scene;
      const headNode = h.getNormalizedBoneNode('head');
      const neckNode = h.getNormalizedBoneNode('neck') || headNode;
      const hipsNode = h.getNormalizedBoneNode('hips');
      const out = {L: [], R: []};
      for (const [i, pose] of motion.entries()) {
        await breathe();
        applyPose(nodes, hips, pose);
        root.updateMatrixWorld(true);
        const headC = nativePos(vrm, headNode).add(info.face.eyeMid.clone().applyQuaternion(nativeQuat(vrm, headNode)));
        const axisA = nativePos(vrm, hipsNode), axisB = nativePos(vrm, neckNode);
        for (const side of ['L', 'R']) {
          const fr = frames[side];
          const c = corrections[i][side];
          if (c) nudgeArm(vrm, fr, c.grip, c.target);
          const palmLocal = info.hands[side].palm;
          const total = V();
          for (let iter = 0; iter < 3; iter++) {
            const handQ = nativeQuat(vrm, fr.hand);
            const wrist = nativePos(vrm, fr.hand);
            const palm = wrist.clone().add(palmLocal.clone().applyQuaternion(handQ));
            const toAxis = new THREE.Line3(axisA, axisB).closestPointToPoint(wrist, true, V()).distanceTo(wrist);
            let step = null;
            if (palm.distanceTo(headC) < 0.22) {
              const pen = armPenetration(vrm, info, side, ['face'], false, 0.03, 2);
              if (pen.depth > 0.003 && pen.dir) step = pen.dir.multiplyScalar(pen.depth + 0.004);
            }
            if (!step && toAxis < 0.35) {
              const pen = armPenetration(vrm, info, side, ['torso', 'hips'], true, 0.045, 3);
              if (pen.depth > 0.003 && pen.dir) step = pen.dir.multiplyScalar(pen.depth + 0.004);
            }
            if (!step) break;
            total.add(step);
            nudgeArm(vrm, fr, palmLocal, palm.add(step));
          }
          out[side].push(total);
        }
      }
      // 推的量按时间平滑：先在前后几帧里取最大（推开要提前一点开始、晚一点结束），再做三角窗平均
      const result = motion.map(() => ({L: null, R: null}));
      for (const side of ['L', 'R']) {
        const len = out[side].map(v => v.length());
        if (!len.some(x => x > 0)) continue;
        const grown = len.map((_, i) => Math.max(...len.slice(Math.max(0, i - 3), i + 4)));
        const soft = smoothSeries(grown, 3);
        out[side].forEach((v, i) => {
          if (soft[i] < 0.001) return;
          // 方向取附近几帧推的方向平均，长度取平滑后的
          const dir = V();
          for (let k = Math.max(0, i - 3); k <= Math.min(len.length - 1, i + 3); k++) dir.add(out[side][k]);
          if (dir.lengthSq() < 1e-12) return;
          result[i][side] = dir.normalize().multiplyScalar(soft[i]);
        });
      }
      return result;
    }

    /**
     * 给双手加摆动骨骼的碰撞体（手掌球、指尖球、前臂胶囊），只挂给头发和裙子：
     * 手伸到头发、裙子旁边时把它们推开，而不是从手里穿过去。classes 由页面传入
     * （VRMSpringBoneCollider / VRMSpringBoneColliderShapeSphere / VRMSpringBoneColliderShapeCapsule），
     * 这个文件不直接依赖 three-vrm。重复调用只加一次。
     */
    function addHandColliders(vrm, classes) {
      const mgr = vrm?.springBoneManager;
      if (!mgr || !classes?.VRMSpringBoneCollider || withColliders.has(vrm)) return 0;
      const h = vrm.humanoid;
      const rawToHuman = new Map();
      for (const name of Object.keys(h.humanBones)) {
        const raw = h.getRawBoneNode(name);
        if (raw) rawToHuman.set(raw, name);
      }
      const ancestorOf = bone => {
        let b = bone;
        while (b && !rawToHuman.has(b)) b = b.parent;
        return b ? rawToHuman.get(b) : null;
      };
      const {VRMSpringBoneCollider: Collider, VRMSpringBoneColliderShapeSphere: Sphere,
        VRMSpringBoneColliderShapeCapsule: Capsule} = classes;
      const colliders = [];
      for (const p of ['left', 'right']) {
        const hand = h.getRawBoneNode(p + 'Hand');
        const lower = h.getRawBoneNode(p + 'LowerArm');
        const mid = h.getRawBoneNode(p + 'MiddleProximal');
        if (!hand || !lower) continue;
        const toMid = mid ? mid.position.clone() : V(0.08, 0, 0);
        const palm = new Collider(new Sphere({offset: toMid.clone().multiplyScalar(0.55), radius: 0.035}));
        hand.add(palm);
        colliders.push(palm);
        // 五根手指各自有碰撞体：托腮时脸边的头发搭在手指外面，不从指头中间穿过去
        if (Capsule) for (const [finger, r] of [['Thumb', .015], ['Index', .014], ['Middle', .014], ['Ring', .014], ['Little', .013]]) {
          const first = h.getRawBoneNode(p + finger + (finger === 'Thumb' ? 'Metacarpal' : 'Proximal'));
          const second = h.getRawBoneNode(p + finger + (finger === 'Thumb' ? 'Proximal' : 'Intermediate'));
          const last = h.getRawBoneNode(p + finger + 'Distal');
          if (!first || !second || !last) continue;
          for (const [bone, tail, radius] of [[hand, first.position, r + .004], [first, second.position, r], [second, last.position.clone().multiplyScalar(1.9), r - .001]]) {
            const c = new Collider(new Capsule({offset: V(), tail: tail.clone(), radius}));
            bone.add(c);
            colliders.push(c);
          }
        }
        if (Capsule) {
          const fore = new Collider(new Capsule({offset: V(), tail: hand.position.clone(), radius: 0.03}));
          lower.add(fore);
          colliders.push(fore);
          // 上臂也挡：长发垂下来时搭在胳膊外面，不从胳膊里穿出来
          const upper = h.getRawBoneNode(p + 'UpperArm');
          if (upper) { const c = new Collider(new Capsule({offset: V(), tail: lower.position.clone(), radius: 0.05})); upper.add(c); colliders.push(c); }
        }
      }
      if (!colliders.length) return 0;
      const group = {colliders, name: 'gestureHands'};
      let count = 0;
      for (const joint of mgr.joints) {
        const owner = ancestorOf(joint.bone);
        const hairOrSkirt = owner === 'head' || owner === 'neck' || owner === 'hips' || owner === 'spine' ||
          owner === 'leftUpperLeg' || owner === 'rightUpperLeg';
        if (!hairOrSkirt || joint.bone.userData?.freeOfHands || !Array.isArray(joint.colliderGroups)) continue;
        joint.colliderGroups.push(group);
        count++;
      }
      // three-vrm 只在给骨骼排序时登记要跟踪的碰撞体，后来加进去的位置不会更新，会一直停在原点；每次摆动之前自己更新
      const arms = ['left', 'right'].map(p => h.getRawBoneNode(p + 'UpperArm') || h.getRawBoneNode(p + 'LowerArm')).filter(Boolean), update = mgr.update.bind(mgr);
      mgr.update = delta => {
        for (const arm of arms) arm.updateWorldMatrix(true, true);
        update(delta);
      };
      withColliders.add(vrm);
      return count;
    }

    return {buildMocapClip, analyze, addHandColliders, mocap: M, labels: LABELS,
      // 实验台检查换算用
      armFrame, armParams, armQuats,
      // stand-motion.js 用的基础件
      kit: {analyze, armFrame, armParams, armTarget, armPenetration, mixArm, arrive: K.arrive, keepOut, idleBase, nudgeArm, nativePos, nativeQuat, setNativeQuat, savePose, restorePose}};
  }

  window.GestureLibrary = {
    names: Object.keys(M),
    labels: LABELS,
    emotionOf: name => M[name]?.emotion || 'neutral',
    has: name => Object.prototype.hasOwnProperty.call(M, name),
    /** 是不是动作捕捉片段（要先加载 fileOf(name) 这个 .vrma）。现在所有动作都是。 */
    isMocap: name => Object.prototype.hasOwnProperty.call(M, name),
    fileOf: name => M[name]?.file || null,
    create: THREE => lib(THREE),
  };
})();
