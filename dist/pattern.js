(() => {
  // Adapted from the supplied Dot pattern. Each layer samples its own seeded noise field.
  function hash(x, y, seed) {
    let n = Math.imul(x,374761393) + Math.imul(y,668265263) + Math.imul(seed,144269);
    n = Math.imul(n ^ (n >>> 13),1274126177);
    return ((n ^ (n >>> 16)) >>> 0) / 4294967296;
  }
  function noise(x, y, seed) {
    const i=Math.floor(x), j=Math.floor(y);
    let u=x-i, v=y-j;
    u=u*u*(3-2*u); v=v*v*(3-2*v);
    const a=hash(i,j,seed), b=hash(i+1,j,seed), c=hash(i,j+1,seed), d=hash(i+1,j+1,seed);
    return (a+(b-a)*u)*(1-v)+(c+(d-c)*u)*v;
  }

  function paint(ctx, width, height, seconds, bands) {
    ctx.fillStyle='#070707';
    ctx.fillRect(0,0,width,height);
    for (const dots of [true,false]) {
      const step=dots?6.3:12.4, seed=335939+(dots?701435:951525);
      const phase=(dots ? 0.808 : 0.646)+seconds*(dots ? 0.19 : 0.135);
      ctx.fillStyle=dots?'#e3e3e3':'#737373';
      ctx.beginPath();
      for(let x=step*.5;x<width+step/2;x+=step) {
        const band=bands?bands[Math.min(bands.length-1,Math.floor(x/width*bands.length))]:0;
        for(let y=step*.5;y<height+step/2;y+=step){
          const u=x/(dots?77:64)+phase,v=y/(dots?77:64)+phase*.41;
          const n=noise(u,v,seed);
          const field=dots?(n+.25*noise(u*2,v*2,seed+3)-.41)*2.3:
            n*.62+noise(u*2,v*2,seed+8)*.26+noise(u*4,v*4,seed+12)*.12;
          const value=Math.min(1,field+band*.42);
          if(value<(dots ? 0.38 : 0.61))continue;
          const size=(dots?3.8:9.4)*(1-(1-value)*(dots ? 0.34 : 0.70));
          if(dots){ctx.moveTo(x+size/2,y);ctx.arc(x,y,size/2,0,Math.PI*2);}
          else ctx.rect(x-size/2,y-size/2,size,size);
        }
      }
      ctx.fill();
    }
  }

  function mount(canvas, signal) {
    if(!canvas || !window.CanvasRenderingContext2D) return null;
    const ctx=canvas.getContext('2d');
    if(!ctx)return null;
    const motion=window.matchMedia('(prefers-reduced-motion: reduce)');
    let frame=0,active=false,visible=true,last=-Infinity,disposed=false;
    function draw(time){
      frame=0;
      if(disposed || !visible || document.hidden || !canvas.isConnected)return;
      if(time-last>=55){
        last=time;
        const width=canvas.clientWidth,height=canvas.clientHeight;
        if(width && height){
          const ratio=Math.min(window.devicePixelRatio||1,2);
          const w=Math.round(width*ratio),h=Math.round(height*ratio);
          if(canvas.width!==w || canvas.height!==h){canvas.width=w;canvas.height=h;}
          ctx.setTransform(ratio,0,0,ratio,0,0);
          const state=signal();
          paint(ctx,width,height,motion.matches?0:state.seconds,motion.matches?null:state.bands);
        }
      }
      if(active && !motion.matches)frame=requestAnimationFrame(draw);
    }
    function refresh(){
      cancelAnimationFrame(frame);frame=0;last=-Infinity;
      if(!disposed && visible && !document.hidden)frame=requestAnimationFrame(draw);
    }
    const size=new ResizeObserver(refresh);size.observe(canvas);
    const view=window.IntersectionObserver?new IntersectionObserver(entries=>{
      visible=entries[0].isIntersecting;refresh();
    }):null;
    view?.observe(canvas);
    document.addEventListener('visibilitychange',refresh);
    motion.addEventListener('change',refresh);
    refresh();
    return {
      setActive(next){if(next!==active){active=next;refresh();}},
      refresh,
      destroy(){
        disposed=true;cancelAnimationFrame(frame);size.disconnect();view?.disconnect();
        document.removeEventListener('visibilitychange',refresh);motion.removeEventListener('change',refresh);
      }
    };
  }
  window.FretPattern=Object.freeze({mount});
})();
