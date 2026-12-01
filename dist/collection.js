import * as T from './assets/three/three.module.min.js';
import { makeCase, studioMap } from './case-model.js';

const layouts = ['Skewed','Wave','Shelf','Arc'];
const pageSize = 7;

function galleryPose(layout, t, spread, count) {
  const offset = t * spread;
  const single = count === 1;
  if (single) return [0,0,0,-.09,-.32,.035];
  switch(layout) {
    case 'Wave': return [offset,Math.sin(t*3.1)*.76,Math.cos(t*3)*.27,-.23+t*.27,-.37+t*.65,Math.cos(t*3)*.22];
    case 'Shelf': return [offset*.86,0,t*.17,-.13,-1.03,-.035];
    case 'Arc': return [offset*.93,(.48-t*t)*1.18,-t*t*.92,-.18,-t*.95,-t*.32];
    default: return [offset,t*.68,-t*.77,-.16,-.52,-.055];
  }
}

class RecordCollection extends HTMLElement {
  connectedCallback() {
    this.innerHTML = `<section class="cd-room" aria-label="Interactive CD collection">
      <div class="cd-heading"><h2>CD collection</h2><span class="cd-counter"></span></div>
      <div class="cd-stage"><canvas tabindex="0" aria-label="3D cases. Choose a song below or tap a case to inspect it."></canvas></div>
      <div class="cd-controls">
        <div class="cd-layouts" role="group" aria-label="Collection layout"></div>
        <label class="cd-picker"><span class="sr-only">Inspect a case</span><select></select></label>
        <div class="cd-inspect" hidden>
          <div class="cd-track"><strong></strong><span></span></div>
          <div class="cd-actions"><button type="button" data-action="rotate">Rotate</button><button type="button" data-action="lid">Open lid</button><button type="button" data-action="practice">Practice song</button><button type="button" data-action="back">Back to cases</button></div>
        </div>
        <div class="cd-pages" hidden><button type="button" data-action="prev">Previous cases</button><button type="button" data-action="next">Next cases</button></div>
      </div></section>`;
    this.$ = s => this.querySelector(s);
    this.canvas = this.$('canvas');
    try {
      this.renderer = new T.WebGLRenderer({canvas:this.canvas,alpha:true,antialias:true,powerPreference:'low-power'});
    } catch {
      this.replaceChildren(); this.hidden=true; return;
    }
    this.renderer.setPixelRatio(Math.min(devicePixelRatio || 1,2));
    this.scene = new T.Scene();
    this.camera = new T.OrthographicCamera(-5,5,2,-2,.1,60);
    this.camera.position.z=15;
    this.environment=studioMap(this.renderer);
    this.scene.environment=this.environment.texture;
    this.scene.add(new T.HemisphereLight(0xfffaf0,0x8c93b3,1.7));
    const key=new T.DirectionalLight(0xffffff,1.9);
    key.position.set(-3,5,6); this.scene.add(key);
    this.items=[]; this.page=0; this.angle=0; this.pitch=0;
    this.motion = matchMedia('(prefers-reduced-motion: reduce)');
    try { this.layout=localStorage.getItem('fretroom.cd-layout'); } catch {}
    if (!layouts.includes(this.layout)) this.layout=layouts[0];
    const layoutGroup=this.$('.cd-layouts');
    for (const name of layouts) {
      const button=document.createElement('button');
      button.type='button'; button.textContent=name;
      button.onclick=()=>{
        this.layout=name;
        try { localStorage.setItem('fretroom.cd-layout',name); } catch {}
        this.sync(); this.paintSoon();
      };
      layoutGroup.append(button);
    }
    this.$('select').onchange=e=>{
      const song=this.records.find(s=>s.id===e.target.value);
      if(song) this.inspect(song);
    };
    this.$('.cd-controls').onclick=e=>{
      const action=e.target.closest('[data-action]')?.dataset.action;
      if(action==='back') this.leave();
      if(action==='practice' && this.selected) this.onPractice(this.selected.id);
      if(action==='rotate') this.angle+=Math.PI/2;
      if(action==='lid') this.openLid=!this.openLid;
      if(action==='prev' || action==='next'){
        this.page+=action==='next'?1:-1;
        this.populate(); return;
      }
      if(action){this.sync();this.paintSoon();}
    };
    this.bindCanvas();
    this.resize=new ResizeObserver(()=>this.measure());
    this.resize.observe(this.$('.cd-stage'));
    this.refresh();
  }

  refresh() {
    if(!this.renderer) return;
    this.records ||= [];
    this.hidden = !this.records.length;
    this.page=0; this.selected=null; this.openLid=false;
    const pick=this.$('select');
    pick.replaceChildren(new Option('Inspect a case…',''));
    this.records.forEach(s=>pick.add(new Option(s.title+(s.artist?' · '+s.artist:''),s.id)));
    this.populate();
  }
  populate() {
    this.items.forEach(item=>{ this.scene.remove(item.root); item.dispose(); });
    this.items=this.records.slice(this.page*pageSize,(this.page+1)*pageSize).map(s=>{
      const item=makeCase(s,()=>this.paintSoon());
      this.scene.add(item.root); return item;
    });
    this.snap=true; this.sync(); this.measure();
  }
  measure() {
    const stage=this.$('.cd-stage');
    const w=stage.clientWidth,h=stage.clientHeight;
    if (!w || !h) return;
    const n=this.items.length;
    this.compact=w<540;
    this.spread=Math.max(0,Math.min(this.compact?2.85:5.6,(n-1)*(this.compact ? .63 : .91)));
    const halfW=this.selected?2.48:Math.max(1.8,this.spread+1.33);
    const halfH=Math.max(this.selected?1.37:1.72,halfW*h/w);
    this.camera.top=halfH; this.camera.bottom=-halfH;
    this.camera.right=halfH*w/h; this.camera.left=-this.camera.right;
    this.camera.updateProjectionMatrix();
    this.renderer.setSize(w,h,false); this.paintSoon();
  }
  inspect(song) {
    const page=Math.floor(this.records.indexOf(song)/pageSize);
    this.selected=song; this.angle=-.18; this.pitch=.075; this.openLid=false;
    if(page!==this.page){this.page=page;this.populate();}
    this.sync(); this.measure();
    this.$('[data-action=lid]').focus({preventScroll:true});
  }
  leave() {
    this.selected=null; this.openLid=false;
    this.sync();this.measure(); this.$('select').focus({preventScroll:true});
  }
  sync() {
    const active=!!this.selected;
    this.$('.cd-layouts').hidden=active;
    this.$('.cd-picker').hidden=active;
    this.$('.cd-inspect').hidden=!active;
    this.$('.cd-pages').hidden=active || this.records.length<=pageSize;
    this.$('[data-action=prev]').disabled=this.page===0;
    this.$('[data-action=next]').disabled=(this.page+1)*pageSize>=this.records.length;
    this.$('.cd-track strong').textContent=this.selected?.title||'';
    this.$('.cd-track span').textContent=this.selected?.artist||'';
    this.$('select').value=this.selected?.id||'';
    this.$('[data-action=lid]').textContent=this.openLid?'Close lid':'Open lid';
    this.$('[data-action=lid]').setAttribute('aria-pressed',String(!!this.openLid));
    this.$('.cd-counter').textContent=active?'Drag to rotate':this.records.length>pageSize
      ? (1+this.page*pageSize)+'–'+Math.min((this.page+1)*pageSize,this.records.length)+' / '+this.records.length
      : 'Select a case';
    this.canvas.style.cursor=active?'grab':'pointer';
    this.canvas.setAttribute('aria-label',active?'Rotate case with left and right arrows. Press Escape to return.':'3D collection. Tap a case or choose a song with Inspect a case.');
    for (const b of this.$('.cd-layouts').children) b.setAttribute('aria-pressed',String(b.textContent===this.layout));
  }
  bindCanvas() {
    const c=this.canvas;
    c.onpointerdown=e=>{
      if(!e.isPrimary || e.button!==0) return;
      this.gesture={id:e.pointerId,x:e.clientX,y:e.clientY,angle:this.angle,pitch:this.pitch};
      c.setPointerCapture(e.pointerId);
    };
    c.onpointermove=e=>{
      const g=this.gesture;
      if(!this.selected || g?.id!==e.pointerId) return;
      this.angle=g.angle+(e.clientX-g.x)*.014;
      this.pitch=T.MathUtils.clamp(g.pitch+(e.clientY-g.y)*.01,-1.5,1.5);
      this.paintSoon();
    };
    c.onpointerup=e=>{
      const g=this.gesture; this.gesture=null;
      if(g?.id!==e.pointerId || this.selected || Math.hypot(e.clientX-g.x,e.clientY-g.y)>10)return;
      const r=c.getBoundingClientRect(),ray=new T.Raycaster();
      ray.setFromCamera(new T.Vector2((e.clientX-r.left)/r.width*2-1,1-(e.clientY-r.top)/r.height*2),this.camera);
      const hit=ray.intersectObjects(this.items.map(i=>i.root),true)[0];
      if(hit){
        let obj=hit.object;while(obj.parent && obj.parent!==this.scene)obj=obj.parent;
        const item=this.items.find(i=>i.root===obj); if(item)this.inspect(item.song);
      }
    };
    c.onpointercancel=()=>{this.gesture=null;};
    this.onkeydown=e=>{
      if(!this.selected) return;
      if(e.key==='Escape'){e.preventDefault();this.leave();}
      if(e.target===c && ['ArrowLeft','ArrowRight'].includes(e.key)){
        e.preventDefault(); this.angle+=(e.key==='ArrowLeft'?-1:1)*Math.PI/8; this.paintSoon();
      }
    };
    this.addEventListener('keydown',this.onkeydown);
    c.addEventListener('webglcontextlost',e=>{
      e.preventDefault(); this.hidden=true;
      cancelAnimationFrame(this.frame);this.frame=0;
    });
  }
  paintSoon() {
    if(this.renderer && !this.frame && this.isConnected && !this.hidden)
      this.frame=requestAnimationFrame(()=>this.paint());
  }
  paint() {
    this.frame=0;
    let moving=false;
    const ease=this.snap || this.motion.matches?1:.19;
    const approach=(from,to)=>{
      if(Math.abs(to-from)<.002)return to;
      if(ease<1)moving=true;
      return from+(to-from)*ease;
    };
    const n=this.items.length;
    this.items.forEach((item,index)=>{
      const chosen=item.song===this.selected;
      item.root.visible=!this.selected || chosen;
      if(!item.root.visible)return;
      const t=n>1?index/(n-1)*2-1:0;
      const pose=chosen?[this.openLid?Math.cos(this.angle)*.97:0,0,0,this.pitch,this.angle,0]:
        galleryPose(this.layout,t,this.spread,n);
      if(this.compact && !chosen) pose[1]*=1.65;
      const p=item.root.position,r=item.root.rotation;
      p.set(approach(p.x,pose[0]),approach(p.y,pose[1]),approach(p.z,pose[2]));
      r.set(approach(r.x,pose[3]),approach(r.y,pose[4]),approach(r.z,pose[5]),'YXZ');
      item.hinge.rotation.y=approach(item.hinge.rotation.y,chosen&&this.openLid?-Math.PI:0);
    });
    this.snap=false; this.renderer.render(this.scene,this.camera);
    if(moving)this.paintSoon();
  }
  disconnectedCallback() {
    if(!this.renderer)return;
    cancelAnimationFrame(this.frame);this.frame=0;
    this.resize.disconnect();this.removeEventListener('keydown',this.onkeydown);
    this.items.forEach(i=>i.dispose());this.environment.dispose();this.renderer.dispose();
    this.renderer.forceContextLoss();this.renderer=null;
  }
}

customElements.define('fret-collection',RecordCollection);
