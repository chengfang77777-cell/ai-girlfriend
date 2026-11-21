(function (root, factory) {
  if (typeof module === 'object' && module.exports) module.exports = factory();
  else root.CompanionBackground = factory();
})(typeof globalThis !== 'undefined' ? globalThis : this, function () {
  'use strict';
  // Chat backgrounds, redrawn 2026-11-12. Two layers per scene:
  //   * scenery  – painted once into a cached canvas when the theme or the
  //                window size changes (gradients, mountains, trees, soft focus);
  //   * live     – a handful of sprite draws per frame on top of that cache
  //                (drifting light, clouds, aurora, petals, snow …), at most 60 fps.
  //                (It used to be 30; on 200 Hz+ displays that looked steppy next
  //                to the avatar, and one paint costs about 0.1 ms of script.)
  // Nothing in the live layer blurs, measures text or allocates per frame.
  const TAU = Math.PI * 2;
  const ALIASES = Object.freeze({dreamy_starry:'stars', sakura_falling:'sakura',
    cozy_room:'warm_glow', gradient_glow:'glow', fresh_meadow:'fireflies',
    sunset_dusk:'sunrays', ice_world:'snowflakes', mystic_night:'nebula'});
  // kind: what floats in the live layer; max: particle cap; dark: night scene;
  // density: one particle per this many CSS pixels.
  const PRESETS = Object.freeze({
    dreamy_starry:{kind:'stars',max:90,density:9000,dark:true,light:'205,212,255',accent:'255,176,206'},
    sakura_falling:{kind:'petals',max:58,density:13000,light:'255,244,246',accent:'255,178,202'},
    cozy_room:{kind:'dust',max:40,density:17000,light:'255,238,204',accent:'255,240,212'},
    gradient_glow:{kind:'dust',max:26,density:26000,light:'255,255,255',accent:'255,190,210'},
    fresh_meadow:{kind:'seeds',max:34,density:20000,light:'255,255,244',accent:'255,246,190'},
    sunset_dusk:{kind:'dust',max:30,density:22000,light:'255,226,176',accent:'255,170,140'},
    ice_world:{kind:'snow',max:96,density:8500,light:'255,255,255',accent:'214,232,255'},
    mystic_night:{kind:'stars',max:70,density:11000,dark:true,light:'214,255,236',accent:'150,255,200'}
  });
  const clamp = (v,lo,hi) => Math.max(lo,Math.min(hi,v));
  const smooth = v => {v=clamp(v,0,1);return v*v*(3-2*v);};
  const wrap = v => ((v % 1) + 1) % 1;
  const rgba = (rgb,alpha) => `rgba(${rgb},${alpha})`;
  const resolve = id => Object.hasOwn(PRESETS,id) ? id :
    Object.keys(ALIASES).find(key => ALIASES[key]===id) || 'dreamy_starry';
  // Scenery uses its own seeded generator so mountains and trees stay where
  // they are when the window is resized.
  function rng(seed) {
    let a=seed>>>0;
    return () => {
      a=(a+0x6D2B79F5)>>>0;let t=a;
      t=Math.imul(t^(t>>>15),t|1);t^=t+Math.imul(t^(t>>>7),t|61);
      return ((t^(t>>>14))>>>0)/4294967296;
    };
  }

  function create(canvas, options={}) {
    const environment = options.window || (typeof window!=='undefined' ? window : null);
    const doc = options.document || canvas.ownerDocument;
    const createCanvas = options.createCanvas || (() => doc.createElement('canvas'));
    const random = options.random || Math.random;
    const hidden = options.isHidden || (() => !!doc?.hidden);
    const context = canvas.getContext('2d',{alpha:false});
    const base = createCanvas(), previous = createCanvas(), scratch = createCanvas();
    const baseContext = base.getContext('2d',{alpha:false});
    const previousContext = previous.getContext('2d',{alpha:false});
    const scratchContext = scratch.getContext('2d');
    const sprites = new Map(), listeners=[];
    let width=1,height=1,ratio=1,id=resolve(options.theme),particles=[];
    let span=1,far=1,k=1,scene={};
    let time=0,frames=0,lastTick=null,lastPaint=-Infinity,wasHidden=false;
    let transition=1,transitionElapsed=1.5,dirty=true,disposed=false;
    let quiet=false,motion=1,reduced=!!options.reducedMotion;
    let motionMode='system';
    let pointer={x:0,y:0},target={x:0,y:0};
    let hover=0,pointerInside=false,press=null,effectTime=0,lastTrail=-Infinity;
    let blooms=[],trail=[],resizeTimer=null;
    const preference=environment?.matchMedia?.('(prefers-reduced-motion: reduce)');
    if (options.reducedMotion===undefined) reduced=!!preference?.matches;

    function listen(owner,event,handler) {
      if (!owner?.addEventListener) return;
      owner.addEventListener(event,handler,{passive:true});
      listeners.push(() => owner.removeEventListener(event,handler));
    }

    // ------------------------------------------------------------ sprites
    function sprite(key,w,h,paint) {
      if (sprites.has(key)) return sprites.get(key);
      const surface=createCanvas();surface.width=w;surface.height=h;
      paint(surface.getContext('2d'),w,h);
      sprites.set(key,surface);return surface;
    }
    // Soft round light with a long tail.
    const glow = rgb => sprite(`glow:${rgb}`,128,128,ctx => {
      const g=ctx.createRadialGradient(64,64,0,64,64,64);
      g.addColorStop(0,rgba(rgb,.9));g.addColorStop(.18,rgba(rgb,.54));
      g.addColorStop(.52,rgba(rgb,.14));g.addColorStop(1,rgba(rgb,0));
      ctx.fillStyle=g;ctx.fillRect(0,0,128,128);
    });
    // Wide colour field for the mesh-gradient scene: near-Gaussian falloff.
    const blob = rgb => sprite(`blob:${rgb}`,256,256,ctx => {
      const g=ctx.createRadialGradient(128,128,0,128,128,128);
      for (let i=0;i<=10;i++) g.addColorStop(i/10,rgba(rgb,(Math.exp(-i*i/22)*.92*(1-i/10)).toFixed(3)));
      ctx.fillStyle=g;ctx.fillRect(0,0,256,256);
    });
    // Small bright point with a halo (stars, snow, dust, fireflies).
    const dot = rgb => sprite(`dot:${rgb}`,48,48,ctx => {
      const g=ctx.createRadialGradient(24,24,0,24,24,24);
      g.addColorStop(0,'rgba(255,255,255,1)');g.addColorStop(.2,rgba(rgb,.86));
      g.addColorStop(.5,rgba(rgb,.2));g.addColorStop(1,rgba(rgb,0));
      ctx.fillStyle=g;ctx.fillRect(0,0,48,48);
    });
    const petal = variant => sprite(`petal:${variant}`,64,48,ctx => {
      const g=ctx.createLinearGradient(12,10,52,36);
      g.addColorStop(0,'#fffafa');g.addColorStop(.5,variant?'#ffc4d6':'#ffd9e4');
      g.addColorStop(1,variant?'#f58fb0':'#ffa9c4');
      ctx.fillStyle=g;ctx.beginPath();ctx.moveTo(8,24);
      ctx.bezierCurveTo(22,0,51,2,55,18);ctx.lineTo(48,22);
      ctx.lineTo(55,26);ctx.bezierCurveTo(50,42,25,47,8,24);ctx.fill();
      ctx.strokeStyle='rgba(255,250,250,.55)';ctx.lineWidth=1;
      ctx.beginPath();ctx.moveTo(10,24);ctx.quadraticCurveTo(32,18,48,22);ctx.stroke();
    });
    // A cloud: a row of blurred puffs, slightly shaded underneath.
    const cloud = (seed,rgb,shade) => sprite(`cloud:${seed}:${rgb}:${shade}`,384,192,ctx => {
      const r=rng(seed);
      ctx.filter='blur(7px)';ctx.fillStyle=rgba(rgb,.96);
      for (let i=0;i<11;i++) {
        const u=i/10,radius=22+Math.sin(u*Math.PI)*38*(.65+r()*.5);
        ctx.beginPath();ctx.arc(62+u*260,124-radius*.6-r()*8,radius,0,TAU);ctx.fill();
      }
      ctx.fillRect(74,104,236,26);
      ctx.filter='none';ctx.globalCompositeOperation='source-atop';
      const g=ctx.createLinearGradient(0,40,0,150);
      g.addColorStop(0,rgba(shade,0));g.addColorStop(1,rgba(shade,.55));
      ctx.fillStyle=g;ctx.fillRect(0,0,384,192);
    });
    // Aurora curtain: vertical rays, brightest along a wavy lower edge.
    const aurora = seed => sprite(`aurora:${seed}`,512,256,ctx => {
      const r=rng(seed),a=r()*TAU,b=r()*TAU,c=r()*TAU;
      ctx.filter='blur(3px)';
      for (let x=0;x<512;x+=3) {
        const edge=smooth(x/70)*smooth((512-x)/70);
        const power=(.45+.55*Math.sin(x*.017+a)**2)*(.55+.45*Math.sin(x*.049+b)**2)*edge;
        const bottom=226-24*Math.sin(x*.011+c),tall=70+power*150;
        const g=ctx.createLinearGradient(0,bottom,0,bottom-tall);
        g.addColorStop(0,rgba('120,255,190',(power*.9).toFixed(3)));
        g.addColorStop(.25,rgba('70,235,190',(power*.6).toFixed(3)));
        g.addColorStop(.65,rgba('90,170,255',(power*.24).toFixed(3)));
        g.addColorStop(1,'rgba(160,110,255,0)');
        ctx.fillStyle=g;ctx.fillRect(x,bottom-tall,4,tall);
      }
    });
    const crescent = () => sprite('crescent',128,128,ctx => {
      const g=ctx.createLinearGradient(16,16,112,112);
      g.addColorStop(0,'#fffdf4');g.addColorStop(1,'#ffe2b4');
      ctx.fillStyle=g;ctx.beginPath();ctx.arc(64,64,56,0,TAU);ctx.fill();
      ctx.globalCompositeOperation='destination-out';ctx.filter='blur(1.2px)';
      ctx.beginPath();ctx.arc(92,50,52,0,TAU);ctx.fill();
    });
    const grain = () => sprite('grain',128,128,ctx => {
      const data=ctx.createImageData(128,128);
      for(let i=0;i<data.data.length;i+=4) {
        const shade=random()<.5?0:255;
        data.data[i]=data.data[i+1]=data.data[i+2]=shade;
        data.data[i+3]=8+Math.floor(random()*8);
      }
      ctx.putImageData(data,0,0);
    });

    // ------------------------------------------------------------ drawing helpers
    function light(ctx,x,y,r,rgb,alpha) {
      ctx.globalAlpha=clamp(alpha,0,1);ctx.drawImage(glow(rgb),x-r,y-r,r*2,r*2);ctx.globalAlpha=1;
    }
    function disc(ctx,x,y,r,fill) {
      ctx.fillStyle=fill;ctx.beginPath();ctx.arc(x,y,Math.max(r,.01),0,TAU);ctx.fill();
    }
    function oval(ctx,x,y,rx,ry,turn,fill) {
      ctx.fillStyle=fill;ctx.beginPath();
      ctx.ellipse(x,y,Math.max(rx,.01),Math.max(ry,.01),turn,0,TAU);ctx.fill();
    }
    function shape(ctx,fill,draw) {
      ctx.fillStyle=fill;ctx.beginPath();draw(ctx);ctx.closePath();ctx.fill();
    }
    function vertical(ctx,top,bottom,stops) {
      const g=ctx.createLinearGradient(0,top,0,bottom);
      for (const [offset,color] of stops) g.addColorStop(offset,color);
      return g;
    }
    function sky(ctx,stops,bottom=height) {
      ctx.fillStyle=vertical(ctx,0,bottom,stops);ctx.fillRect(0,0,width+1,height+1);
    }
    // Paint into the scratch layer, then lay it on the scenery slightly out of
    // focus. This is what gives the scenes depth; it only runs while baking.
    function soft(blur,draw,alpha=1) {
      const ctx=scratchContext;
      ctx.setTransform(1,0,0,1,0,0);ctx.clearRect(0,0,scratch.width,scratch.height);
      ctx.setTransform(ratio,0,0,ratio,0,0);ctx.globalAlpha=1;
      draw(ctx);
      baseContext.save();baseContext.setTransform(1,0,0,1,0,0);
      baseContext.globalAlpha=alpha;baseContext.filter=`blur(${(blur*ratio*Math.max(k,.5)).toFixed(2)}px)`;
      baseContext.drawImage(scratch,0,0);baseContext.restore();
    }
    // A skyline as a function of u (0..1) → y in pixels. `sharp` mixes in ridged
    // peaks for rocky mountains; 0 gives rolling hills.
    function ridgeLine(seed,level,amplitude,sharp=0) {
      const r=rng(seed),p=[r()*TAU,r()*TAU,r()*TAU,r()*TAU];
      const f=[.8+r()*.7,1.9+r()*1.2,4.3+r()*2.5,9+r()*5];
      return u => {
        let n=Math.sin(u*f[0]*TAU+p[0])*.5+Math.sin(u*f[1]*TAU+p[1])*.28+
          Math.sin(u*f[2]*TAU+p[2])*.14+Math.sin(u*f[3]*TAU+p[3])*.08;
        if (sharp) {
          const peaks=(1-Math.abs(Math.sin(u*f[1]*Math.PI+p[2])))*1.25+
            (1-Math.abs(Math.sin(u*f[2]*Math.PI+p[3])))*.55-1;
          n=n*(1-sharp)+peaks*sharp;
        }
        return height*(level-amplitude*n);
      };
    }
    function tracePath(ctx,line,steps) {
      ctx.beginPath();ctx.moveTo(0,height+1);
      for (let i=0;i<=steps;i++) ctx.lineTo(i/steps*width,line(i/steps));
      ctx.lineTo(width,height+1);ctx.closePath();
    }
    function ridge(ctx,line,fill,steps=96) {
      tracePath(ctx,line,steps);ctx.fillStyle=fill;ctx.fill();
    }
    // Rocky range with a lit side and a shaded side on every peak.
    function snowRange(ctx,seed,level,amplitude,body,shade) {
      const line=ridgeLine(seed,level,amplitude,.78),steps=128,ys=[];
      for (let i=0;i<=steps;i++) ys.push(line(i/steps));
      ridge(ctx,line,body,steps);
      ctx.save();tracePath(ctx,line,steps);ctx.clip();
      const r=rng(seed+7);ctx.fillStyle=shade;
      for (let i=2;i<steps-1;i++) {
        if (!(ys[i]<ys[i-1]&&ys[i]<=ys[i+1]&&ys[i]<ys[i-2])) continue;
        let j=i+1;while(j<steps&&ys[j+1]>=ys[j]) j++;
        const px=i/steps*width,py=ys[i],vx=j/steps*width,drop=height-py;
        ctx.beginPath();ctx.moveTo(px,py);
        for (let s=1;s<=6;s++) {
          ctx.lineTo(px+(s%2?1:-.35)*amplitude*height*.13*(.6+r())+(vx-px)*.1*s/6,py+drop*s/6);
        }
        ctx.lineTo(vx+(vx-px)*.9+drop*.25,height+1);ctx.lineTo(vx,ys[j]);ctx.closePath();ctx.fill();
      }
      ctx.restore();
      return line;
    }
    function stars(ctx,seed,count,bottom) {
      const r=rng(seed),tints=['255,255,255','206,220,255','255,228,206'];
      for (let i=0;i<count;i++) {
        const x=r()*width,y=Math.pow(r(),1.35)*bottom;
        disc(ctx,x,y,(.35+r()*r()*1.25)*Math.max(k,.7),rgba(tints[Math.floor(r()*3)%3],(.22+r()*.7).toFixed(2)));
      }
    }
    function pine(ctx,x,ground,tall,color,snow) {
      const wide=tall*.44;
      ctx.fillStyle=color;ctx.fillRect(x-wide*.05,ground-tall*.14,wide*.1,tall*.14);
      for (let i=0;i<4;i++) {
        const top=ground-tall+i*tall*.2,bottom=top+tall*.38,half=wide*(.22+i*.11);
        shape(ctx,color,p=>{p.moveTo(x,top);p.lineTo(x+half,bottom);p.lineTo(x-half,bottom);});
        if (snow) shape(ctx,snow,p=>{
          const h=bottom-top;p.moveTo(x,top);p.lineTo(x+half*.3,top+h*.32);p.lineTo(x+half*.08,top+h*.27);
          p.lineTo(x-half*.14,top+h*.46);p.lineTo(x-half*.46,top+h*.48);
        });
      }
    }
    function blossoms(ctx,r,x,y,spread,count,size) {
      const tones=['#ffdbe6','#ffc6d8','#ffb1c9','#fff3f7','#ffa0be'];
      for (let i=0;i<count;i++) {
        const angle=r()*TAU,distance=Math.sqrt(r())*spread;
        ctx.globalAlpha=.55+r()*.4;
        disc(ctx,x+Math.cos(angle)*distance,y+Math.sin(angle)*distance*.7,size*(.55+r()*.7),tones[Math.floor(r()*5)%5]);
      }
      ctx.globalAlpha=1;
    }
    // A tree crown or bush: many small puffs, lighter on top, darker underneath.
    function canopy(ctx,r,x,y,rx,ry,tones,count,puff=1) {
      for (let i=0;i<count;i++) {
        const angle=r()*TAU,distance=Math.sqrt(r());
        const ox=Math.cos(angle)*distance*rx,oy=Math.sin(angle)*distance*ry;
        const shade=clamp((oy/Math.max(ry,.01)+1)*.5+(r()-.5)*.3,0,.999);
        disc(ctx,x+ox,y+oy,rx*(.2+r()*.16)*puff,tones[Math.floor(shade*tones.length)]);
      }
    }
    const PINKS=['#fff1f6','#ffdfe9','#ffc8da','#f9adc7','#ee96b6'];
    const GREENS=['#a3dd8f','#82cc77','#63b867','#4da35b','#3f8e52'];
    // A tapering branch that carries blossom clusters along its outer part.
    function bough(ctx,r,x0,y0,x1,y1,x2,y2,x3,y3,thick) {
      ctx.strokeStyle='rgba(98,66,70,.92)';ctx.lineCap='round';
      let px=x0,py=y0;const marks=[];
      for (let i=1;i<=12;i++) {
        const t=i/12,m=1-t;
        const x=m*m*m*x0+3*m*m*t*x1+3*m*t*t*x2+t*t*t*x3;
        const y=m*m*m*y0+3*m*m*t*y1+3*m*t*t*y2+t*t*t*y3;
        ctx.lineWidth=Math.max(.6,thick*(1-t*.82));
        ctx.beginPath();ctx.moveTo(px,py);ctx.lineTo(x,y);ctx.stroke();
        if (i>2) marks.push([x,y]);
        px=x;py=y;
      }
      for (const [x,y] of marks) {
        blossoms(ctx,r,x+(r()-.5)*thick*3,y+(r()-.3)*thick*3.4,thick*(2.6+r()*1.6),14+Math.floor(r()*10),thick*(.62+r()*.3));
      }
    }
    function tuft(ctx,r,x,ground,tall,color) {
      ctx.strokeStyle=color;ctx.lineCap='round';ctx.lineWidth=Math.max(.8,1.6*k);ctx.beginPath();
      for (let i=0;i<7;i++) {
        const lean=(r()-.5)*tall*.9,h=tall*(.5+r()*.6),x0=x+(r()-.5)*tall*.4;
        ctx.moveTo(x0,ground);ctx.quadraticCurveTo(x0+lean*.3,ground-h*.6,x0+lean,ground-h);
      }
      ctx.stroke();
    }

    // ------------------------------------------------------------ scenery (baked)
    const BAKE = {
      // Indigo night that warms to rose at the horizon, the Milky Way, a crescent moon.
      dreamy_starry(ctx) {
        sky(ctx,[[0,'#070b26'],[.3,'#141a4c'],[.55,'#35307a'],[.72,'#6f4b93'],[.84,'#c27f9f'],[.93,'#f0ad9e'],[1,'#f6c6a8']],height*.9);
        const r=rng(11);
        for (let i=0;i<30;i++) {
          const t=i/29,x=width*(.02+t*.96)+(r()-.5)*width*.06,y=height*(.6-t*.6)+(r()-.5)*height*.1;
          light(ctx,x,y,span*(.1+r()*.12),i%4===0?'255,170,205':'150,165,255',.05+r()*.05);
        }
        for (let i=0;i<420;i++) {
          const t=r(),spread=(r()+r()+r()-1.5)*.16;
          disc(ctx,width*(.02+t*.96)+spread*width*.3,height*(.6-t*.6)+spread*height,
            (.3+r()*r())*Math.max(k,.7),rgba('235,238,255',(.2+r()*.55).toFixed(2)));
        }
        stars(ctx,12,260,height*.74);
        const moon={x:width*.16,y:height*.25,r:span*.05};scene.moon=moon;
        light(ctx,moon.x,moon.y,moon.r*5.2,'255,236,205',.34);
        const side=moon.r*2*64/56;
        ctx.drawImage(crescent(),moon.x-side*.5,moon.y-side*.5,side,side);
        soft(1.6,c => {
          ridge(c,ridgeLine(21,.77,.05,.35),vertical(c,height*.68,height*.9,[[0,'#6a4f95'],[1,'#8a5f97']]));
        },.9);
        ridge(ctx,ridgeLine(22,.84,.045,.2),vertical(ctx,height*.76,height,[[0,'#2f2869'],[1,'#3d2f6e']]));
        const near=ridgeLine(23,.92,.03);
        ridge(ctx,near,vertical(ctx,height*.86,height,[[0,'#15133f'],[1,'#0d0b2a']]));
        const t=rng(24);
        for (let i=0;i<14;i++) {
          const u=i<7?t()*.2:.8+t()*.2;
          pine(ctx,u*width,near(u)+4*k,span*(.07+t()*.09),'#0c0a28');
        }
      },
      // Spring morning: pale blue into blush, blossom boughs reaching in from the corners.
      sakura_falling(ctx) {
        sky(ctx,[[0,'#a6d0f4'],[.34,'#d3e4f8'],[.6,'#f9e2ec'],[.8,'#fff0ea'],[1,'#fff6ec']],height*.86);
        light(ctx,width*.7,height*.16,span*.75,'255,246,226',.75);
        soft(2.4,c => {
          const back=ridgeLine(31,.69,.04);
          ridge(c,back,vertical(c,height*.62,height*.8,[[0,'#e7b9d2'],[1,'#f4d3e0']]));
          const r=rng(32);
          for (let i=0;i<26;i++) {
            const u=r(),size=span*(.028+r()*.03);
            canopy(c,r,u*width,back(u)-size*.5,size*1.5,size,PINKS,14);
          }
        },.85);
        soft(1.5,c => {
          const middle=ridgeLine(33,.79,.028);
          ridge(c,middle,vertical(c,height*.74,height*.92,[[0,'#e4efcf'],[1,'#cfe6bb']]));
          const r=rng(34);
          for (let i=0;i<11;i++) {
            const u=(i+.2+r()*.6)/11,ground=middle(u),size=span*(.05+r()*.045);
            c.strokeStyle='rgba(122,86,90,.8)';c.lineWidth=Math.max(1,size*.1);c.lineCap='round';
            c.beginPath();c.moveTo(u*width,ground+size*.12);c.quadraticCurveTo(u*width+size*.1,ground-size*.4,u*width+size*.04,ground-size*.9);c.stroke();
            canopy(c,r,u*width,ground-size*1.25,size*1.45,size*.85,PINKS,90,.5);
          }
        });
        const lawn=ridgeLine(35,.87,.018);
        ridge(ctx,lawn,vertical(ctx,height*.83,height,[[0,'#d5ecc0'],[.5,'#b9dfa6'],[1,'#a3d295']]));
        const r=rng(36);
        for (let i=0;i<340;i++) {
          const u=r(),y=lawn(u)+r()*r()*(height-lawn(u));
          ctx.globalAlpha=.35+r()*.5;
          oval(ctx,u*width,y,(1.6+r()*2.6)*k,(.9+r()*1.2)*k,r()*TAU,r()<.3?'#fff4f7':'#ffc3d6');
        }
        ctx.globalAlpha=1;
        soft(.9,c => {
          const b=rng(37),t=9*Math.max(k,.6);
          bough(c,b,-width*.03,height*.2,width*.08,height*.12,width*.2,height*.22,width*.34,height*.15,t);
          bough(c,b,width*.07,height*.145,width*.11,height*.22,width*.15,height*.27,width*.2,height*.33,t*.6);
          bough(c,b,width*.18,height*.19,width*.22,height*.12,width*.26,height*.1,width*.31,height*.07,t*.5);
          bough(c,b,width*1.03,height*.13,width*.92,height*.07,width*.84,height*.2,width*.72,height*.16,t);
          bough(c,b,width*.9,height*.12,width*.87,height*.22,width*.83,height*.28,width*.8,height*.36,t*.6);
        });
        // Out-of-focus blossom right in front of the lens.
        soft(9,c => {
          const b=rng(38);
          blossoms(c,b,width*.02,height*.06,span*.15,26,span*.035);
          blossoms(c,b,width*.99,height*.02,span*.13,22,span*.032);
          blossoms(c,b,width*.01,height*.97,span*.1,14,span*.03);
        },.72);
      },
      // An evening room: dusk through the window, lamp light, string lights.
      cozy_room(ctx) {
        const floor=height*.77;
        const wall=ctx.createLinearGradient(0,0,width,height);
        wall.addColorStop(0,'#f9e9d4');wall.addColorStop(.6,'#f1d3b3');wall.addColorStop(1,'#e6bd98');
        ctx.fillStyle=wall;ctx.fillRect(0,0,width+1,height+1);
        const lamp={x:width*.73,y:height*.36,ground:floor+height*.05};scene.lamp=lamp;
        light(ctx,lamp.x,lamp.y+span*.04,span*.5,'255,226,170',.6);
        scene.bulbs=[];
        soft(.8,c => {
          // window with the evening outside
          const x=width*.065,y=height*.15,w=Math.max(width*.24,span*.3),h=height*.45;
          c.save();c.beginPath();c.rect(x,y,w,h);c.clip();
          c.fillStyle=vertical(c,y,y+h,[[0,'#4d62ad'],[.42,'#9c82bf'],[.72,'#f1a78a'],[.9,'#ffd3a0'],[1,'#ffe6bd']]);
          c.fillRect(x,y,w,h);
          stars(c,41,26,y+h*.4);
          light(c,x+w*.62,y+h*.8,w*.5,'255,214,160',.75);
          const hills=ridgeLine(42,(y+h*.9)/height,.022);
          ridge(c,hills,'rgba(96,78,132,.82)');
          c.restore();
          scene.window={x:x+w*.5,y:y+h*.5,r:Math.max(w,h)*.9};
          const frame=7*Math.max(k,.6);
          c.strokeStyle='#fffaf0';c.lineWidth=frame;c.strokeRect(x,y,w,h);
          c.lineWidth=frame*.6;c.beginPath();c.moveTo(x+w*.5,y);c.lineTo(x+w*.5,y+h);
          c.moveTo(x,y+h*.42);c.lineTo(x+w,y+h*.42);c.stroke();
          c.fillStyle='#fff6e8';c.fillRect(x-w*.05,y+h,w*1.1,frame*1.5);
          c.fillStyle='rgba(150,104,70,.22)';c.fillRect(x-w*.05,y+h+frame*1.5,w*1.1,frame*.7);
          // sheer curtains, gathered at both sides
          c.strokeStyle='#b48a66';c.lineWidth=frame*.55;c.lineCap='round';
          c.beginPath();c.moveTo(x-w*.16,y-frame*2.2);c.lineTo(x+w*1.16,y-frame*2.2);c.stroke();
          for (const [left,sign] of [[x-w*.13,1],[x+w*1.13,-1]]) {
            const cw=w*.3,ch=h*1.2,top=y-frame*2.2;
            const g=c.createLinearGradient(left,0,left+cw*sign,0);
            g.addColorStop(0,'rgba(255,250,240,.96)');g.addColorStop(.6,'rgba(255,246,232,.82)');g.addColorStop(1,'rgba(255,244,228,.5)');
            shape(c,g,p=>{
              p.moveTo(left,top);p.lineTo(left+cw*sign,top);
              p.bezierCurveTo(left+cw*.9*sign,top+ch*.4,left+cw*.6*sign,top+ch*.7,left+cw*.72*sign,top+ch);
              p.lineTo(left,top+ch);
            });
            c.strokeStyle='rgba(206,170,136,.28)';c.lineWidth=Math.max(.8,1.4*k);
            for (let i=1;i<=4;i++) {
              const fold=left+cw*sign*i/5;c.beginPath();c.moveTo(fold,top);
              c.bezierCurveTo(fold-cw*.02*sign,top+ch*.4,fold-cw*.1*sign,top+ch*.7,fold-cw*.06*sign,top+ch);c.stroke();
            }
          }
          // pictures on the wall
          for (const [u,v,w2,h2,a,b] of [[.5,.2,.085,.19,'#f6cfd0','#cfe0f2'],[.6,.25,.06,.12,'#d7ead2','#f7e3bd']]) {
            const fx=width*u,fy=height*v,fw=Math.max(width*w2,span*w2*1.1),fh=height*h2;
            c.fillStyle='rgba(150,104,70,.16)';c.fillRect(fx+3*k,fy+4*k,fw,fh);
            c.fillStyle='#fffaf2';c.fillRect(fx,fy,fw,fh);
            const art=c.createLinearGradient(fx,fy,fx+fw,fy+fh);art.addColorStop(0,a);art.addColorStop(1,b);
            c.fillStyle=art;c.fillRect(fx+fw*.12,fy+fh*.1,fw*.76,fh*.8);
            disc(c,fx+fw*.62,fy+fh*.4,fw*.12,'rgba(255,255,255,.75)');
          }
          // floor, skirting, rug
          c.fillStyle=vertical(c,floor,height,[[0,'#c99a70'],[1,'#a9764f']]);c.fillRect(0,floor,width+1,height-floor+1);
          c.strokeStyle='rgba(96,58,32,.13)';c.lineWidth=Math.max(.8,1.2*k);c.beginPath();
          for (let i=-9;i<=9;i++) { c.moveTo(width*(.5+i*.075),floor);c.lineTo(width*(.5+i*.18),height+1); }
          c.stroke();
          c.fillStyle='#fff5e8';c.fillRect(0,floor-height*.024,width+1,height*.024);
          c.fillStyle='rgba(120,80,50,.2)';c.fillRect(0,floor,width+1,Math.max(1,2*k));
          oval(c,width*.47,height*.915,width*.3,height*.065,0,'rgba(246,226,212,.9)');
          oval(c,width*.47,height*.915,width*.24,height*.048,0,'rgba(232,176,170,.5)');
          oval(c,width*.47,height*.915,width*.17,height*.032,0,'rgba(250,236,224,.85)');
          // evening light through the panes
          const beam=c.createLinearGradient(width*.2,floor,width*.5,height);
          beam.addColorStop(0,'rgba(255,232,180,.5)');beam.addColorStop(1,'rgba(255,224,170,.12)');
          shape(c,beam,p=>{p.moveTo(width*.2,floor+height*.012);p.lineTo(width*.42,floor+height*.012);p.lineTo(width*.66,height+1);p.lineTo(width*.3,height+1);});
          c.strokeStyle='rgba(150,100,60,.16)';c.lineWidth=Math.max(1,3*k);
          c.beginPath();c.moveTo(width*.31,floor+height*.012);c.lineTo(width*.48,height+1);c.stroke();
          // floor lamp
          c.strokeStyle='#8a6248';c.lineWidth=Math.max(1,3*k);c.lineCap='round';
          c.beginPath();c.moveTo(lamp.x,lamp.ground);c.lineTo(lamp.x,lamp.y+span*.05);c.stroke();
          oval(c,lamp.x,lamp.ground,span*.045,span*.012,0,'#8a6248');
          const shade=c.createLinearGradient(0,lamp.y-span*.05,0,lamp.y+span*.06);
          shade.addColorStop(0,'#fff0cf');shade.addColorStop(1,'#ffdfa6');
          shape(c,shade,p=>{p.moveTo(lamp.x-span*.045,lamp.y-span*.05);p.lineTo(lamp.x+span*.045,lamp.y-span*.05);
            p.lineTo(lamp.x+span*.075,lamp.y+span*.06);p.lineTo(lamp.x-span*.075,lamp.y+span*.06);});
          // potted plant
          const px=width*.045+span*.03,py=floor+height*.075,r=rng(44);
          const greens=['#5c8f5a','#4a7a4c','#79a86c','#3f6d45'];
          for (let i=0;i<11;i++) {
            const angle=-Math.PI/2+(i/10-.5)*2.5+(r()-.5)*.3,long=span*(.085+r()*.06);
            const cx=px+Math.cos(angle)*long*.8,cy=py-span*.07+Math.sin(angle)*long*.8;
            oval(c,cx,cy,long*.55,long*.2,angle,greens[i%4]);
          }
          shape(c,'#d59a6c',p=>{p.moveTo(px-span*.045,py-span*.075);p.lineTo(px+span*.045,py-span*.075);p.lineTo(px+span*.034,py);p.lineTo(px-span*.034,py);});
          c.fillStyle='#e3ad80';c.fillRect(px-span*.05,py-span*.085,span*.1,span*.018);
          // string lights
          const x0=width*.34,x1=width*1.02,y0=height*.135,sag=height*.075;
          const count=Math.round(clamp((x1-x0)/(46*Math.max(k,.5)),6,34));
          c.strokeStyle='rgba(126,92,70,.55)';c.lineWidth=Math.max(.7,1.1*k);c.beginPath();
          for (let i=0;i<=48;i++) {
            const t=i/48,x=x0+(x1-x0)*t,y=y0+Math.sin(t*Math.PI*2.5)**2*sag+t*height*.01;
            if (i) c.lineTo(x,y); else c.moveTo(x,y);
          }
          c.stroke();
          for (let i=0;i<count;i++) {
            const t=(i+.5)/count,x=x0+(x1-x0)*t,y=y0+Math.sin(t*Math.PI*2.5)**2*sag+t*height*.01+4*k;
            disc(c,x,y,3*Math.max(k,.6),'#fff3c9');scene.bulbs.push([x,y]);
          }
        });
        light(ctx,width*.19,height*.38,span*.42,'255,236,196',.3);
      },
      // The quietest one: a pale field that the live colour blobs drift across.
      gradient_glow(ctx) {
        const g=ctx.createLinearGradient(0,0,width,height);
        g.addColorStop(0,'#fff1ee');g.addColorStop(.5,'#f3f0ff');g.addColorStop(1,'#eaf6fb');
        ctx.fillStyle=g;ctx.fillRect(0,0,width+1,height+1);
        ctx.drawImage(blob('255,196,214'),width*.55,-height*.2,far*.8,far*.8);
        ctx.drawImage(blob('186,214,255'),-far*.25,height*.35,far*.8,far*.8);
      },
      // Summer hillside under a wide sky.
      fresh_meadow(ctx) {
        sky(ctx,[[0,'#4fa8ee'],[.35,'#86c8f6'],[.62,'#c3e6fa'],[.8,'#e6f5ee'],[1,'#f3f9e2']],height*.74);
        light(ctx,width*.15,height*.19,span*.7,'255,252,226',.85);
        disc(ctx,width*.15,height*.19,span*.036,'rgba(255,255,246,.95)');
        soft(1.4,c => {
          for (const [u,v,size,seed,alpha] of [[.3,.3,.3,51,.9],[.62,.2,.36,52,.95],[.86,.36,.26,53,.85],[.05,.44,.24,54,.8],[.47,.45,.2,55,.7]]) {
            const w=Math.max(width*size,span*size*1.2);c.globalAlpha=alpha;
            c.drawImage(cloud(seed,'255,255,255','150,190,225'),width*u-w*.5,height*v-w*.25,w,w*.5);
          }
          c.globalAlpha=1;
          ridge(c,ridgeLine(56,.69,.03),vertical(c,height*.62,height*.8,[[0,'#a9d6c6'],[1,'#93cdb0']]));
        });
        soft(.8,c => {
          const middle=ridgeLine(57,.75,.04);
          ridge(c,middle,vertical(c,height*.68,height*.9,[[0,'#93d48d'],[1,'#73c377']]));
          const r=rng(58);
          for (let i=0;i<22;i++) {
            const u=r(),ground=middle(u),size=span*(.016+r()*.022);
            canopy(c,r,u*width,ground-size*.55,size*(1.5+r()),size,GREENS,38,.62);
          }
        });
        const near=ridgeLine(59,.86,.035);
        ridge(ctx,near,vertical(ctx,height*.78,height,[[0,'#86d672'],[.5,'#62bd5f'],[1,'#49a653']]));
        const r=rng(60);
        for (let i=0;i<190;i++) {
          const u=r(),y=near(u)+6*k+r()*(height-near(u));
          disc(ctx,u*width,y,(1+r()*1.7)*k,['#ffffff','#fff3a6','#ffd0e0'][Math.floor(r()*3)%3]);
        }
        const front=ridgeLine(61,.972,.012);
        ridge(ctx,front,vertical(ctx,height*.94,height,[[0,'#3f9a4d'],[1,'#2f8444']]));
        scene.front=front;
        // sprites the live layer will need, made now rather than on its first frame
        cloud(62,'255,255,255','160,196,228');cloud(63,'255,255,255','160,196,228');
      },
      // Sun on the sea, the sky running from indigo down to gold.
      sunset_dusk(ctx) {
        const horizon=height*.64,sun={x:width*.3,y:horizon-height*.012,r:span*.062};
        scene.horizon=horizon;scene.sun=sun;
        sky(ctx,[[0,'#27285f'],[.28,'#5f4792'],[.5,'#b55c90'],[.68,'#ef7f72'],[.84,'#ffab69'],[1,'#ffd98f']],horizon);
        light(ctx,sun.x,sun.y,span*.95,'255,196,120',.85);
        light(ctx,sun.x,sun.y,span*.36,'255,236,180',.9);
        soft(1.1,c => {
          for (const [u,v,size,seed,rgb,shade,alpha] of [
            [.62,.13,.62,71,'120,86,150','84,60,128',.62],[.16,.2,.5,72,'150,96,156','98,66,134',.6],
            [.78,.33,.56,73,'236,128,140','255,196,150',.72],[.42,.4,.44,74,'255,160,130','255,214,150',.78],
            [.08,.47,.36,75,'255,176,128','255,226,160',.7],[.92,.52,.4,76,'240,140,130','255,206,150',.66]]) {
            const w=Math.max(width*size,span*size*1.3);c.globalAlpha=alpha;
            c.drawImage(cloud(seed,rgb,shade),width*u-w*.5,height*v-w*.11,w,w*.22);
          }
          c.globalAlpha=1;
        });
        const g=ctx.createRadialGradient(sun.x,sun.y,0,sun.x,sun.y,sun.r);
        g.addColorStop(0,'#fffbe6');g.addColorStop(.7,'#ffe9a8');g.addColorStop(1,'#ffcf7a');
        disc(ctx,sun.x,sun.y,sun.r,g);
        soft(1.2,c => {
          c.save();c.beginPath();c.rect(0,0,width+1,horizon+1);c.clip();
          ridge(c,ridgeLine(77,.637,.03,.3),'rgba(104,64,120,.86)');c.restore();
        });
        ctx.fillStyle=vertical(ctx,horizon,height,[[0,'#f9a878'],[.07,'#d2718a'],[.3,'#7d4f94'],[.7,'#3c2f6e'],[1,'#241f52']]);
        ctx.fillRect(0,horizon,width+1,height-horizon+1);
        const path=scratchContext.createLinearGradient(0,horizon,0,height);
        path.addColorStop(0,'rgba(255,226,160,.8)');path.addColorStop(.5,'rgba(255,190,130,.34)');path.addColorStop(1,'rgba(255,170,120,.06)');
        soft(16,c => {
          shape(c,path,p=>{p.moveTo(sun.x-sun.r*.7,horizon);p.lineTo(sun.x+sun.r*.7,horizon);p.lineTo(sun.x+width*.1,height+1);p.lineTo(sun.x-width*.1,height+1);});
        },.85);
        ctx.fillStyle=vertical(ctx,horizon,horizon+height*.03,[[0,'rgba(255,214,160,.5)'],[1,'rgba(255,214,160,0)']]);
        ctx.fillRect(0,horizon,width+1,height*.03);
        const r=rng(78);scene.glints=[];
        for (let i=0;i<150;i++) {
          const depth=Math.pow(r(),1.6),y=horizon+depth*(height-horizon),reach=sun.r*.8+depth*width*.13;
          const x=sun.x+(r()-.5)*2*reach,w=(6+depth*26)*k*(.5+r());
          if (i<46) scene.glints.push([x,y,w,r()*TAU,.6+r()*1.4]);
          else { ctx.fillStyle=rgba('255,238,196',(.16+r()*.34).toFixed(2));ctx.fillRect(x-w*.5,y,w,Math.max(1,(1+depth*1.4)*k)); }
        }
        ctx.strokeStyle='rgba(255,255,255,.045)';ctx.lineWidth=Math.max(.6,k);ctx.beginPath();
        for (let i=1;i<34;i++) { const y=horizon+Math.pow(i/34,1.7)*(height-horizon);ctx.moveTo(0,y);ctx.lineTo(width,y); }
        ctx.stroke();
        const shore=ridgeLine(79,.975,.02);
        ridge(ctx,shore,'#1b1638');
        const t=rng(80);
        for (let i=0;i<26;i++) { const u=i<13?t()*.26:.74+t()*.26;tuft(ctx,t,u*width,shore(u)+2*k,span*(.04+t()*.05),'#1b1638'); }
        cloud(64,'255,150,136','255,214,156');cloud(65,'142,92,156','98,66,134');
      },
      // Bright cold morning: lit and shaded peaks, a snowfield, pines at the edges.
      ice_world(ctx) {
        sky(ctx,[[0,'#7fabe2'],[.4,'#b6d3f1'],[.72,'#e3eefa'],[1,'#fbfdff']],height*.72);
        light(ctx,width*.2,height*.2,span*.72,'255,255,255',.85);
        disc(ctx,width*.2,height*.2,span*.03,'rgba(255,255,255,.9)');
        soft(1.8,c => {
          snowRange(c,81,.6,.12,vertical(c,height*.36,height*.76,[[0,'#f4f8fe'],[1,'#b9cde6']]),'rgba(120,152,206,.42)');
        },.92);
        light(ctx,width*.5,height*.66,far*.6,'255,255,255',.35);
        soft(.7,c => {
          const range=snowRange(c,82,.71,.085,vertical(c,height*.54,height*.86,[[0,'#ffffff'],[1,'#a8c1e2']]),'rgba(96,134,196,.46)');
          const r=rng(83);
          for (let i=0;i<34;i++) { const u=r();pine(c,u*width,range(u)+height*(.045+r()*.05),span*(.022+r()*.022),'rgba(84,112,146,.75)'); }
        });
        scene.mist=height*.76;
        const field=ridgeLine(84,.81,.018);
        ridge(ctx,field,vertical(ctx,height*.78,height,[[0,'#ffffff'],[.6,'#e6eef9'],[1,'#d3e1f3']]));
        ridge(ctx,ridgeLine(85,.9,.026),vertical(ctx,height*.86,height,[[0,'#f6f9fe'],[1,'#c6d7ee']]));
        const r=rng(86);
        for (let i=0;i<13;i++) {
          const left=i<7,u=left?.01+r()*.15:.85+r()*.14,tall=span*(.17+r()*.2);
          pine(ctx,u*width,field(u)+height*(.03+r()*.1),tall,i%3?'#44708f':'#3a6282','rgba(246,250,255,.95)');
        }
        for (let i=0;i<70;i++) {
          const u=r();disc(ctx,u*width,field(u)+r()*(height-field(u)),(.6+r())*k,'rgba(255,255,255,.9)');
        }
      },
      // Aurora over a mountain lake.
      mystic_night(ctx) {
        const horizon=height*.69;scene.horizon=horizon;
        sky(ctx,[[0,'#030a1e'],[.45,'#08203a'],[.8,'#0f3b47'],[1,'#1b5a58']],horizon);
        stars(ctx,91,300,horizon*.92);
        light(ctx,width*.5,height*.5,far*.55,'70,225,170',.2);
        soft(1.4,c => {
          c.save();c.beginPath();c.rect(0,0,width+1,horizon+1);c.clip();
          ridge(c,ridgeLine(92,.655,.075,.5),vertical(c,height*.5,horizon,[[0,'#123448'],[1,'#0d2b3b']]));c.restore();
        });
        ctx.save();ctx.beginPath();ctx.rect(0,0,width+1,horizon+1);ctx.clip();
        const near=ridgeLine(93,.685,.045,.3);
        ridge(ctx,near,'#06151f');
        const r=rng(94);
        for (let i=0;i<30;i++) { const u=i<15?r()*.3:.7+r()*.3;pine(ctx,u*width,near(u)+3*k,span*(.03+r()*.05),'#040f18'); }
        ctx.restore();
        ctx.fillStyle=vertical(ctx,horizon,height,[[0,'#124a50'],[.18,'#0c3340'],[.6,'#071c2b'],[1,'#040f1b']]);
        ctx.fillRect(0,horizon,width+1,height-horizon+1);
        ctx.globalAlpha=.3;ctx.drawImage(glow('90,240,180'),-width*.1,horizon-height*.06,width*1.2,height*.34);ctx.globalAlpha=1;
        const w=rng(95);
        for (let i=0;i<60;i++) {
          const depth=Math.pow(w(),1.5),y=horizon+depth*(height-horizon),len=(14+depth*70)*k;
          ctx.fillStyle=rgba(i%3?'150,255,214':'200,225,255',(.04+w()*.09).toFixed(2));
          ctx.fillRect(w()*width-len*.5,y,len,Math.max(1,(1+depth)*k));
        }
        const bank=ridgeLine(96,.972,.02);
        ridge(ctx,bank,'#020912');
        const t=rng(97);
        for (let i=0;i<28;i++) { const u=i<14?t()*.3:.7+t()*.3;tuft(ctx,t,u*width,bank(u)+2*k,span*(.04+t()*.06),'#020912'); }
        aurora(101);aurora(102);aurora(103);dot('206,255,150');
      }
    };

    function paintBase() {
      const p=PRESETS[id],ctx=baseContext;
      ctx.setTransform(ratio,0,0,ratio,0,0);
      ctx.globalAlpha=1;ctx.globalCompositeOperation='source-over';
      span=Math.min(width,height);far=Math.max(width,height);k=span/700;scene={};
      BAKE[id](ctx);
      ctx.setTransform(ratio,0,0,ratio,0,0);ctx.globalAlpha=1;
      // A quiet edge falloff gives the stage depth without tinting the model.
      const vignette=ctx.createRadialGradient(width*.5,height*.42,span*.3,width*.5,height*.42,far*.85);
      vignette.addColorStop(0,'rgba(20,24,48,0)');vignette.addColorStop(1,p.dark?'rgba(2,6,20,.42)':'rgba(40,44,80,.13)');
      ctx.fillStyle=vignette;ctx.fillRect(0,0,width+1,height+1);
      // Fixed fine grain dithers shallow gradients without sparkling or adding
      // work to the live animation; it is baked into this cached scenery.
      ctx.save();ctx.globalCompositeOperation='soft-light';
      ctx.fillStyle=ctx.createPattern(grain(),'repeat');ctx.fillRect(0,0,width+1,height+1);ctx.restore();
    }
    function seedParticles() {
      const p=PRESETS[id],desired=clamp(Math.round(width*height/p.density),Math.min(18,p.max),p.max);
      while(particles.length<desired) particles.push({u:random(),v:random(),depth:.2+random()*.8,
        phase:random()*TAU,drift:(random()-.5)*.026,fall:.025+random()*.035});
      particles.length=desired;
    }
    function resize(w,h,dpr=1) {
      if (disposed) return;
      width=Math.max(1,Number.isFinite(w)?w:1);height=Math.max(1,Number.isFinite(h)?h:1);
      ratio=Math.min(clamp(dpr||1,.25,1.5),Math.sqrt(1800000/(width*height)));
      for(const surface of [canvas,base,previous,scratch]) {
        surface.width=Math.max(1,Math.floor(width*ratio));surface.height=Math.max(1,Math.floor(height*ratio));
      }
      transition=1;transitionElapsed=1.5;
      seedParticles();paintBase();dirty=true;
    }
    function setTheme(value,immediate=false) {
      if (disposed) return id;
      const next=resolve(value);
      if (id===next) return id;
      const fade=frames>0&&!reduced&&!immediate;
      if(fade) {
        previousContext.setTransform(1,0,0,1,0,0);
        previousContext.globalAlpha=1;previousContext.drawImage(canvas,0,0);
      }
      id=next;particles=[];blooms=[];trail=[];seedParticles();paintBase();
      transition=fade?0:1;transitionElapsed=fade?0:1.5;dirty=true;
      return id;
    }

    // ------------------------------------------------------------ live layer
    function drifting(ctx,image,u,v,size,aspect,speed,alpha,dx) {
      const w=Math.max(width*size,span*size*1.2),x=wrap(u+time*speed)*(width+w)-w+dx;
      ctx.globalAlpha=alpha;ctx.drawImage(image,x,height*v-w*aspect*.5,w,w*aspect);ctx.globalAlpha=1;
    }
    const LIVE = {
      dreamy_starry(ctx,dx,dy) {
        light(ctx,width*(.64+Math.sin(time*.07)*.08)+dx,height*(.3+Math.cos(time*.05)*.05)+dy,far*.42,'126,118,255',.17);
        light(ctx,width*(.3+Math.cos(time*.06)*.07)+dx*.6,height*(.6+Math.sin(time*.045)*.04)+dy,far*.36,'255,150,196',.14);
        light(ctx,scene.moon.x,scene.moon.y,scene.moon.r*(3.2+Math.sin(time*.5)*.25),'255,238,205',.16+Math.sin(time*.6)*.05);
      },
      sakura_falling(ctx,dx,dy) {
        light(ctx,width*(.68+Math.sin(time*.09)*.06)+dx,height*(.2+Math.cos(time*.07)*.03)+dy,far*.46,'255,246,224',.3+Math.sin(time*.23)*.05);
        light(ctx,width*(.2+Math.cos(time*.08)*.08)+dx*.5,height*(.62+Math.sin(time*.06)*.05)+dy,far*.34,'255,196,214',.2);
      },
      cozy_room(ctx,dx,dy) {
        const w=scene.window,lamp=scene.lamp;
        light(ctx,w.x+dx*.3,w.y+dy*.3,w.r,'255,224,176',.16+Math.sin(time*.31)*.04);
        light(ctx,lamp.x,lamp.y+span*.03,span*(.3+Math.sin(time*.7)*.008),'255,222,160',.34+Math.sin(time*.9)*.04);
        const bulb=glow('255,214,150'),r=11*Math.max(k,.6);
        for (let i=0;i<scene.bulbs.length;i++) {
          ctx.globalAlpha=.5+.3*Math.sin(time*1.1+i*1.9);
          ctx.drawImage(bulb,scene.bulbs[i][0]-r,scene.bulbs[i][1]-r,r*2,r*2);
        }
        ctx.globalAlpha=1;
      },
      gradient_glow(ctx,dx,dy) {
        const fields=[['255,170,150',.2,.22,.12,.31],['255,146,190',.8,.26,.1,.23],['168,150,255',.56,.72,.13,.19],
          ['132,204,255',.14,.82,.1,.27],['150,236,214',.9,.84,.09,.21]];
        const r=far*.5;
        for (let i=0;i<fields.length;i++) {
          const [rgb,u,v,reach,speed]=fields[i];
          const x=width*(u+Math.sin(time*speed*.5+i*1.7)*reach)+dx*(1+i*.3);
          const y=height*(v+Math.cos(time*speed*.4+i*2.3)*reach)+dy;
          ctx.globalAlpha=.62;ctx.drawImage(blob(rgb),x-r,y-r,r*2,r*2);
        }
        ctx.globalAlpha=1;
      },
      fresh_meadow(ctx,dx,dy) {
        light(ctx,width*.15+dx*.4,height*.19+dy*.4,span*(.4+Math.sin(time*.4)*.012),'255,252,226',.24+Math.sin(time*.5)*.04);
        const white=cloud(62,'255,255,255','160,196,228');
        drifting(ctx,white,.1,.27,.34,.5,.0042,.92,dx*.5);
        drifting(ctx,cloud(63,'255,255,255','160,196,228'),.55,.4,.25,.5,.0064,.82,dx*.7);
        drifting(ctx,white,.8,.15,.2,.5,.0031,.7,dx*.3);
        // foreground grass, bending with the breeze
        const front=scene.front,count=Math.round(clamp(width/22,16,60));
        ctx.lineCap='round';ctx.lineWidth=Math.max(1,2.2*k);
        for (const [color,offset] of [['#2f8444',0],['#58b65a',.5]]) {
          ctx.strokeStyle=color;ctx.beginPath();
          for (let i=0;i<count;i++) {
            const u=(i+offset+.5*Math.sin(i*12.9))/count,x=u*width,ground=front(clamp(u,0,1))+3*k;
            const tall=span*(.035+.03*(.5+.5*Math.sin(i*7.3+offset*9)));
            const sway=(Math.sin(time*.9+i*.55)+.5*Math.sin(time*1.7+i*1.3))*tall*.2+dx*.2;
            ctx.moveTo(x,ground);ctx.quadraticCurveTo(x+sway*.35,ground-tall*.65,x+sway,ground-tall);
          }
          ctx.stroke();
        }
      },
      sunset_dusk(ctx,dx,dy) {
        const sun=scene.sun;
        light(ctx,sun.x+dx*.3,sun.y+dy*.3,span*(.3+Math.sin(time*.35)*.012),'255,226,160',.3+Math.sin(time*.45)*.05);
        drifting(ctx,cloud(64,'255,150,136','255,214,156'),.3,.27,.5,.2,.0026,.6,dx*.5);
        drifting(ctx,cloud(65,'142,92,156','98,66,134'),.75,.09,.42,.2,.0036,.5,dx*.4);
        // the sun's path on the water shimmers
        ctx.fillStyle='rgb(255,240,200)';const thick=Math.max(1,1.6*k);
        for (const [x,y,w,phase,speed] of scene.glints) {
          const flash=Math.sin(time*speed+phase);
          if (flash<=0) continue;
          ctx.globalAlpha=flash*flash*.85;ctx.fillRect(x-w*.5+dx*.2,y,w,thick);
        }
        ctx.globalAlpha=1;
      },
      ice_world(ctx,dx,dy) {
        const fog=glow('255,255,255');
        ctx.globalAlpha=.5;
        ctx.drawImage(fog,width*(-.35+Math.sin(time*.05)*.2)+dx,scene.mist-height*.11,width*1.1,height*.22);
        ctx.globalAlpha=.42;
        ctx.drawImage(fog,width*(.3+Math.cos(time*.04)*.22)+dx*.6,scene.mist-height*.08,width*1.05,height*.2);
        ctx.globalAlpha=1;
        light(ctx,width*.2+dx*.3,height*.2+dy*.3,span*(.34+Math.sin(time*.4)*.012),'255,255,255',.2+Math.sin(time*.5)*.04);
      },
      mystic_night(ctx,dx,dy) {
        const horizon=scene.horizon;
        ctx.globalCompositeOperation='lighter';
        for (let i=0;i<3;i++) {
          const sway=Math.sin(time*(.11+i*.03)+i*2.1),w=width*(1.25-i*.12),h=horizon*(.78-i*.1);
          const x=width*(-.18+i*.13)+sway*width*.07+dx*(.4+i*.2),y=horizon*(.02+i*.1)+Math.cos(time*.09+i)*height*.015+dy*.5;
          const lean=Math.sin(time*.07+i*1.3)*.22;
          ctx.setTransform(ratio,0,lean*ratio,ratio,(x-lean*y)*ratio,y*ratio);
          ctx.globalAlpha=.5+.26*Math.sin(time*(.23+i*.05)+i*1.7);
          ctx.drawImage(aurora(101+i),0,0,w,h);
        }
        ctx.setTransform(ratio,0,0,ratio,0,0);
        // its glow on the lake
        ctx.globalAlpha=.16+.07*Math.sin(time*.23);
        ctx.drawImage(glow('100,255,190'),width*(.05+Math.sin(time*.11)*.06),horizon-height*.03,width*.9,height*.3);
        ctx.globalCompositeOperation='source-over';ctx.globalAlpha=1;
        // fireflies along the shore
        const fly=dot('206,255,150'),strength=quiet?.3:1;
        for (let i=0;i<12;i++) {
          const phase=time*(.5+(i%4)*.11)+i*2.4;
          const x=width*(wrap(i*.173+.04)+Math.sin(phase*.5)*.035)+dx*strength;
          const y=height*(.76+wrap(i*.297)*.19+Math.cos(phase*.63)*.025)+dy*strength;
          const size=(7+(i%3)*3)*Math.max(k,.6);
          ctx.globalAlpha=clamp(.15+.75*Math.sin(phase*1.3)**2,0,1);
          ctx.drawImage(fly,x-size,y-size,size*2,size*2);
        }
        ctx.globalAlpha=1;
      }
    };
    function drawParticles(ctx,p) {
      const kind=p.kind,strength=quiet?.3:1,scale=Math.max(k,.6);
      const px=(pointer.x+1)*width*.5,py=(pointer.y+1)*height*.5,reach=span*.27;
      const speck=kind==='petals'?null:dot(kind==='snow'?'255,255,255':kind==='stars'?p.light:p.accent);
      for(const q of particles) {
        const z=q.depth,phase=time*(.65+z*.35)+q.phase;
        let u=q.u,v=q.v;
        if(kind==='petals'||kind==='snow') {
          u=wrap(q.u+q.drift*time*z+Math.sin(phase)*(.02+z*.022));
          v=wrap(q.v+q.fall*time*(.4+z*.6)*(kind==='snow'?1.3:1));
        } else if(kind==='stars') {
          v=q.v*.66;
        } else if(kind==='seeds') {
          u=wrap(q.u+time*(.006+z*.012)+Math.sin(phase*.4)*.02);
          v=wrap(q.v-time*.004*z+Math.cos(phase*.5)*.03);
        } else {
          u=wrap(q.u+q.drift*time*.5+Math.sin(phase*.48)*.05);
          v=wrap(q.v-time*.007*z+Math.cos(phase*.42)*.04);
        }
        let x=u*(width+56)-28+pointer.x*18*z*strength,y=v*(height+56)-28+pointer.y*12*z*strength;
        const vx=x-px,vy=y-py,distance=Math.hypot(vx,vy);
        const influence=(1-smooth(distance/reach))*hover*(quiet?.2:1);
        x+=vx*influence*.25;y+=vy*influence*.25;
        // The periphery can carry richer detail; keep the portrait area quiet.
        const center=u>.34&&u<.66&&v>.12&&v<.68?.55:1;
        const breathing=kind==='stars'?.3+.7*Math.sin(phase*1.3)**2:.58+.42*Math.sin(phase*.6)**2;
        ctx.globalAlpha=clamp((.32+z*.5)*breathing*center+influence*.22,0,.9);
        if(kind==='petals') {
          const size=(4+z*12)*scale,angle=q.phase+time*(.15+z*.17)+influence*.4;
          const flip=.45+.55*Math.abs(Math.cos(phase*.35)),c=Math.cos(angle)*ratio,s=Math.sin(angle)*ratio;
          ctx.setTransform(c*flip,s*flip,-s,c,x*ratio,y*ratio);
          ctx.drawImage(petal(q.phase>Math.PI?1:0),-size,-size*.75,size*2,size*1.5);
        } else {
          const r=(kind==='stars'?3+z*5:kind==='snow'?(z>.82?9+z*9:3+z*8):kind==='seeds'?5+z*6:2.5+z*5)*scale;
          if(kind==='snow'&&z>.82) ctx.globalAlpha*=.55;
          ctx.drawImage(speck,x-r,y-r,r*2,r*2);
        }
      }
      ctx.setTransform(ratio,0,0,ratio,0,0);ctx.globalAlpha=1;
      if(id==='dreamy_starry'&&!quiet&&!reduced) {
        const travel=(time%19-4)/1.4;
        if(travel>0&&travel<1) {
          const x=width*(.34+travel*.26),y=height*(.1+travel*.13);
          ctx.globalAlpha=Math.sin(travel*Math.PI)*.75;
          const tail=ctx.createLinearGradient(x-width*.07,y-height*.035,x,y);
          tail.addColorStop(0,'rgba(220,228,255,0)');tail.addColorStop(1,'rgba(240,244,255,.95)');
          ctx.strokeStyle=tail;ctx.lineWidth=Math.max(1,1.6*k);ctx.lineCap='round';ctx.beginPath();
          ctx.moveTo(x-width*.07,y-height*.035);ctx.lineTo(x,y);ctx.stroke();
          ctx.drawImage(dot(p.light),x-6*scale,y-6*scale,12*scale,12*scale);ctx.globalAlpha=1;
        }
      }
    }
    function drawInteraction(ctx,p) {
      if(reduced) return;
      const warm='255,222,164';
      if(hover>.01) {
        light(ctx,(pointer.x+1)*width*.5,(pointer.y+1)*height*.5,span*.23,
          warm,hover*(quiet?.07:p.dark?.36:.28));
      }
      for(const q of trail) {
        const life=1-(effectTime-q.born)/.9;
        light(ctx,q.u*width,q.v*height-(1-life)*12,8+life*13,warm,life*.3);
      }
      for(const q of blooms) {
        const age=effectTime-q.born,life=1-age/2.4;
        const x=q.u*width,y=q.v*height,r=span*(.035+smooth(age/1.8)*.24);
        light(ctx,x,y,r,warm,Math.min(1,age*8)*life*.72);
        ctx.save();ctx.globalAlpha=life*.18;ctx.strokeStyle=rgba(warm,.8);ctx.lineWidth=1;
        ctx.beginPath();ctx.arc(x,y,r*.64,0,TAU);ctx.stroke();ctx.restore();
        for(let i=0;i<9;i++) {
          const angle=i*2.399+q.phase,distance=(18+i%3*9)+age*(18+i%4*9);
          const sx=x+Math.cos(angle)*distance,sy=y+Math.sin(angle)*distance-age*14;
          if(p.kind==='petals') {
            ctx.save();ctx.globalAlpha=life*.75;ctx.translate(sx,sy);ctx.rotate(angle+age*.6);
            ctx.drawImage(petal(i%2),-6,-4.5,12,9);ctx.restore();
          } else {
            light(ctx,sx,sy,5+life*5,warm,life*.8);
          }
        }
      }
    }
    function frame(stamp) {
      if(disposed||!Number.isFinite(stamp)) return;
      if(hidden()) {wasHidden=true;lastTick=stamp;return;}
      const delta=lastTick===null||wasHidden?0:clamp((stamp-lastTick)/1000,0,.1);
      wasHidden=false;lastTick=stamp;
      if(!reduced) {
        motion+=( (quiet?.26:1)-motion )*(1-Math.exp(-delta*2));
        time+=delta*motion;
        effectTime+=delta;
        blooms=blooms.filter(q=>effectTime-q.born<2.4);
        trail=trail.filter(q=>effectTime-q.born<.9);
        hover+=((pointerInside?1:0)-hover)*(1-Math.exp(-delta*4));
        const follow=1-Math.exp(-delta*2.4);
        pointer.x+=(target.x-pointer.x)*follow;pointer.y+=(target.y-pointer.y)*follow;
        if(transition<1) {
          transitionElapsed+=delta;transition=smooth(transitionElapsed/1.5);
        }
      }
      if(!dirty&&(reduced||stamp-lastPaint<1000/60-.5)) return;
      dirty=false;lastPaint=stamp;frames++;
      const p=PRESETS[id],strength=quiet?.3:1;
      context.setTransform(ratio,0,0,ratio,0,0);
      context.globalAlpha=1;context.globalCompositeOperation='source-over';
      context.drawImage(base,0,0,width,height);
      LIVE[id](context,pointer.x*22*strength,pointer.y*14*strength);
      drawParticles(context,p);drawInteraction(context,p);
      if(transition<1) {
        context.save();context.globalAlpha=1-transition;
        context.drawImage(previous,0,0,width,height);context.restore();
      }
    }
    function setReducedMotion(value) {
      if(reduced===!!value) return;
      reduced=!!value;transition=1;pointer={x:0,y:0};hover=0;blooms=[];trail=[];
      press=null;dirty=true;lastTick=null;
    }
    function setMotionMode(value) {
      motionMode=['gentle','still','system'].includes(value)?value:'system';
      setReducedMotion(motionMode==='system'?!!preference?.matches:motionMode==='still');
    }
    function setPointer(x,y) {
      if(!Number.isFinite(x)||!Number.isFinite(y)||disposed||reduced) return;
      target={x:clamp(x,-1,1),y:clamp(y,-1,1)};
      if(!pointerInside) pointer={...target};
      pointerInside=true;
    }
    function leavePointer() {pointerInside=false;target={x:0,y:0};press=null;}
    function pointerMove(event) {
      if(event.isPrimary===false) return;
      setPointer(event.clientX/width*2-1,event.clientY/height*2-1);
      if(press&&event.pointerId===press.id) press.distance=Math.max(press.distance,Math.hypot(event.clientX-press.x,event.clientY-press.y));
      if(pointerInside&&!reduced&&!quiet&&effectTime-lastTrail>.04) {
        trail.push({u:(target.x+1)*.5,v:(target.y+1)*.5,born:effectTime});
        trail=trail.slice(-14);lastTrail=effectTime;
      }
    }
    function pointerDown(event) {
      if(event.isPrimary===false||event.button!==0||reduced||quiet||disposed) return;
      press={id:event.pointerId,x:event.clientX,y:event.clientY,stamp:event.timeStamp,distance:0};
    }
    function pointerUp(event) {
      if(!press||event.pointerId!==press.id) return;
      const start=press;press=null;
      if(event.isPrimary===false||event.button!==0||reduced||quiet||disposed) return;
      const elapsed=event.timeStamp-start.stamp;
      if(elapsed<0||elapsed>500||start.distance>6||Math.hypot(event.clientX-start.x,event.clientY-start.y)>6) return;
      if(!Number.isFinite(event.clientX)||!Number.isFinite(event.clientY)) return;
      blooms.push({u:clamp(event.clientX/width,0,1),v:clamp(event.clientY/height,0,1),born:effectTime,phase:random()*TAU});
      blooms=blooms.slice(-6);
      if(event.pointerType==='touch') leavePointer();
    }
    // Repainting the scenery is the one expensive step, so while the window is
    // being dragged to a new size the old picture is simply stretched (the
    // canvas is sized by CSS) and the repaint waits until the size settles.
    function windowResized() {
      const apply=() => {resizeTimer=null;resize(environment.innerWidth,environment.innerHeight,environment.devicePixelRatio);};
      if(typeof environment.setTimeout!=='function') return apply();
      if(resizeTimer!==null) environment.clearTimeout(resizeTimer);
      resizeTimer=environment.setTimeout(apply,140);
    }
    function dispose() {
      if(disposed) return;disposed=true;listeners.forEach(remove=>remove());sprites.clear();blooms=[];trail=[];press=null;
      if(resizeTimer!==null) {environment.clearTimeout(resizeTimer);resizeTimer=null;}
    }
    function celebrate() {
      if(disposed||reduced||quiet) return false;
      for(let i=0;i<5;i++) {
        blooms.push({
          u:0.2+i*0.15+(random()-0.5)*0.06,
          v:0.26+(i%2)*0.16+(random()-0.5)*0.06,
          born:effectTime+i*0.08,
          phase:random()*TAU
        });
      }
      blooms=blooms.slice(-10);
      dirty=true;
      return true;
    }
    resize(options.width||environment?.innerWidth||800,options.height||environment?.innerHeight||600,
      options.dpr||environment?.devicePixelRatio||1);
    if(options.motionMode) setMotionMode(options.motionMode);
    listen(environment,'resize',windowResized);
    listen(environment,'pointermove',pointerMove);
    listen(environment,'pointerdown',pointerDown);
    listen(environment,'pointerup',pointerUp);
    listen(environment,'pointercancel',()=>{press=null;});
    listen(environment,'blur',leavePointer);
    listen(environment,'pointerleave',leavePointer);
    listen(doc,'pointerleave',leavePointer);
    listen(preference,'change',event=>{if(motionMode==='system')setReducedMotion(event.matches);});
    listen(environment,'pagehide',dispose);
    return {setTheme,resize,frame,setPointer,setReducedMotion,setMotionMode,celebrate,dispose,
      setQuiet:value=>{quiet=!!value;if(quiet){blooms=[];trail=[];press=null;}},
      getState:()=>({id,time,frames,motion,motionMode,reducedMotion:reduced,transition,particles:particles.length,
        hover,blooms:blooms.length,trail:trail.length,
        width,height,pixelRatio:ratio,pixels:canvas.width*canvas.height})};
  }
  return {create,PRESETS,ALIASES};
});
