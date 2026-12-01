import * as T from './assets/three/three.module.min.js';
import { makeCase, studioMap } from './case-model.js';

const pageSize = 7;

class RecordCollection extends HTMLElement {
  connectedCallback() {
    this.innerHTML = `<section class="cd-room" aria-label="Song shelf">
      <div class="cd-stage"><canvas aria-hidden="true"></canvas></div>
      <div class="cd-pages" hidden>
        <button type="button" data-action="prev" aria-label="Previous cases">‹</button>
        <button type="button" data-action="next" aria-label="Next cases">›</button>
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
    this.items=[]; this.page=0;
    this.motion = matchMedia('(prefers-reduced-motion: reduce)');
    this.$('.cd-pages').onclick=e=>{
      const action=e.target.closest('button')?.dataset.action;
      if(!action)return;
      this.select(null);
      this.page+=action==='next'?1:-1;
      this.populate();
    };
    this.bindCanvas();
    this.resize=new ResizeObserver(()=>this.measure());
    this.resize.observe(this.$('.cd-stage'));
    this.refresh();
    this.dispatchEvent(new Event('caseready'));
  }

  refresh() {
    if(!this.renderer) return;
    this.records ||= [];
    this.hidden = !this.records.length;
    this.page=0; this.selected=null;
    this.populate();
  }
  populate() {
    this.items.forEach(item=>{ this.scene.remove(item.root); item.dispose(); });
    this.items=this.records.slice(this.page*pageSize,(this.page+1)*pageSize).map(s=>{
      const item=makeCase(s,()=>this.paintSoon());
      this.scene.add(item.root); return item;
    });
    this.$('.cd-pages').hidden=this.records.length<=pageSize;
    this.$('[data-action=prev]').disabled=this.page===0;
    this.$('[data-action=next]').disabled=(this.page+1)*pageSize>=this.records.length;
    this.snap=true; this.measure();
  }
  measure() {
    const stage=this.$('.cd-stage');
    const w=stage.clientWidth,h=stage.clientHeight;
    if (!w || !h) return;
    const n=this.items.length;
    this.compact=w<540;
    this.spread=Math.max(0,Math.min(this.compact?2.85:5.6,(n-1)*(this.compact ? .63 : .91)));
    const halfW=Math.max(1.8,this.spread+1.33);
    const halfH=Math.max(1.72,halfW*h/w);
    this.camera.top=halfH; this.camera.bottom=-halfH;
    this.camera.right=halfH*w/h; this.camera.left=-this.camera.right;
    this.camera.updateProjectionMatrix();
    this.renderer.setSize(w,h,false); this.paintSoon();
  }
  select(song) {
    if(!this.renderer || (song && !this.records.includes(song)))return;
    this.selected=song;
    if(song){
      const page=Math.floor(this.records.indexOf(song)/pageSize);
      if(page!==this.page){this.page=page;this.populate();}
    }
    this.paintSoon();
    this.dispatchEvent(new CustomEvent('casechange',{detail:song}));
  }
  bindCanvas() {
    const c=this.canvas;
    c.onpointerdown=e=>{
      if(!e.isPrimary || e.button!==0) return;
      this.gesture={id:e.pointerId,x:e.clientX,y:e.clientY};
      c.setPointerCapture(e.pointerId);
    };
    c.onpointerup=e=>{
      const g=this.gesture; this.gesture=null;
      if(g?.id!==e.pointerId || Math.hypot(e.clientX-g.x,e.clientY-g.y)>10)return;
      const r=c.getBoundingClientRect(),ray=new T.Raycaster();
      ray.setFromCamera(new T.Vector2((e.clientX-r.left)/r.width*2-1,1-(e.clientY-r.top)/r.height*2),this.camera);
      const hit=ray.intersectObjects(this.items.map(i=>i.root),true)[0];
      if(hit){
        let obj=hit.object;while(obj.parent && obj.parent!==this.scene)obj=obj.parent;
        const item=this.items.find(i=>i.root===obj); if(item)this.select(item.song);
      }
    };
    c.onpointercancel=()=>{this.gesture=null;};
    c.addEventListener('webglcontextlost',e=>{
      e.preventDefault(); this.hidden=true;
      this.dispatchEvent(new Event('caseunavailable'));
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
      const t=n>1?index/(n-1)*2-1:0;
      const pose=[t*this.spread,t*(this.compact?1.1:.68)+(chosen ? .16 : 0),
        -t*.77+(chosen ? .48 : 0),-.16,chosen ? -.3 : -.52,-.055];
      const p=item.root.position,r=item.root.rotation;
      p.set(approach(p.x,pose[0]),approach(p.y,pose[1]),approach(p.z,pose[2]));
      r.set(approach(r.x,pose[3]),approach(r.y,pose[4]),approach(r.z,pose[5]),'YXZ');
    });
    this.snap=false; this.renderer.render(this.scene,this.camera);
    if(moving)this.paintSoon();
  }
  disconnectedCallback() {
    if(!this.renderer)return;
    cancelAnimationFrame(this.frame);this.frame=0;
    this.resize.disconnect();
    this.items.forEach(i=>i.dispose());this.environment.dispose();this.renderer.dispose();
    this.renderer.forceContextLoss();this.renderer=null;
  }
}

customElements.define('fret-collection',RecordCollection);
