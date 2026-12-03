import * as T from './assets/three/three.module.min.js';

function labelTexture(song, cover) {
  const paper = document.createElement('canvas');
  paper.width = paper.height = 512;
  const pen = paper.getContext('2d');
  if (cover) {
    const crop = Math.min(cover.naturalWidth, cover.naturalHeight);
    pen.drawImage(cover, (cover.naturalWidth - crop) / 2, (cover.naturalHeight - crop) / 2, crop, crop, 0, 0, 512, 512);
  } else {
    pen.fillStyle = '#444180';
    pen.fillRect(0, 0, 512, 512);
    pen.strokeStyle = '#ef7163';
    pen.lineWidth = 5;
    for (let y = 28; y < 512; y += 26) {
      pen.beginPath();
      pen.moveTo(0, y);
      pen.bezierCurveTo(175, y + 120, 325, y - 130, 512, y);
      pen.stroke();
    }
  }

  const title = song.title.trim().replace(/\s+/g, ' ');
  if (!title) return paper;
  pen.font = 'bold 28px sans-serif';
  pen.textBaseline = 'middle';
  const maxWidth = 344;
  const measure = text => pen.measureText(text).width;
  const lines = [];
  let remaining = title;
  for (let row = 0; row < 2 && remaining; row++) {
    if (measure(remaining) <= maxWidth) {
      lines.push(remaining);
      break;
    }
    const suffix = row === 1 ? '…' : '';
    let prefix = '';
    for (const char of remaining) {
      if (measure(prefix + char + suffix) > maxWidth) break;
      prefix += char;
    }
    const space = prefix.lastIndexOf(' ');
    const line = space > 0 ? prefix.slice(0, space) : prefix;
    lines.push(line.trimEnd() + suffix);
    remaining = remaining.slice(line.length).trimStart();
  }
  const width = Math.ceil(Math.max(...lines.map(measure)));
  const left = (512 - width) / 2;
  const top = 361 - lines.length * 16;
  pen.fillStyle = '#eeefed';
  pen.beginPath();
  pen.roundRect(left - 15, top - 6, width + 30, lines.length * 32 + 12, 7);
  pen.fill();
  pen.fillStyle = '#343168';
  lines.forEach((line, index) => pen.fillText(line, left, top + index * 32 + 16));
  return paper;
}

export function studioMap(renderer) {
  const canvas = document.createElement('canvas');
  canvas.width = 512; canvas.height = 256;
  const ctx = canvas.getContext('2d');
  ctx.fillStyle = '#323743'; ctx.fillRect(0, 0, 512, 256);
  for (const [x,y,w,h,color] of [[10,22,125,58,'#ffffff'],[205,34,22,168,'#ccd9ff'],[321,9,154,73,'#fff1df'],[471,120,12,100,'#ffffff']]) {
    ctx.fillStyle = color; ctx.fillRect(x,y,w,h);
  }
  const texture = new T.CanvasTexture(canvas);
  texture.colorSpace = T.SRGBColorSpace;
  texture.mapping = T.EquirectangularReflectionMapping;
  const generator = new T.PMREMGenerator(renderer);
  const target = generator.fromEquirectangular(texture);
  generator.dispose(); texture.dispose();
  return target;
}

export function makeCase(song, redraw) {
  const root = new T.Group(), hinge = new T.Group();
  const geometry = [], materials = [], textures = [];
  function surface(options) {
    const material = new T.MeshStandardMaterial(options);
    materials.push(material);
    return material;
  }
  const edge = surface({color:0xc2c7ca, metalness:.56, roughness:.19});
  const glass = surface({color:0xd7edff, transparent:true, opacity:.11, metalness:.45, roughness:.08, depthWrite:false});
  const tray = surface({color:0x252629, metalness:.25, roughness:.38});
  const lacquer = surface({color:0x727477, metalness:.76, roughness:.23});
  function part(parent, shape, material, x, y, z) {
    geometry.push(shape);
    const mesh = new T.Mesh(shape,material);
    mesh.position.set(x,y,z); parent.add(mesh);
    return mesh;
  }
  function box(parent, w,h,d, mat,x,y,z) {
    return part(parent,new T.BoxGeometry(w,h,d),mat,x,y,z);
  }
  function rim(parent, cx, z) {
    box(parent,2.12,.021,.045,edge,cx,.938,z);
    box(parent,2.12,.021,.045,edge,cx,-.938,z);
    for (const dx of [-1.054,1.054]) box(parent,.02,1.88,.045,edge,cx+dx,0,z);
  }

  box(root,2.12,1.89,.079,glass,0,0,-.064);
  rim(root,0,-.044);
  box(root,2.04,1.82,.041,tray,0,0,-.016);
  box(root,.135,1.85,.097,lacquer,-.971,0,.016);
  for (let i=0; i<8; i++) box(root,.006,1.81,.013,tray,-1.026+i*.016,0,.069);

  // A printed insert on the outside edge stays visible in the shelf layout.
  const spineCanvas = document.createElement('canvas');
  spineCanvas.width=768; spineCanvas.height=64;
  const ink=spineCanvas.getContext('2d');
  ink.fillStyle='#e7e4db'; ink.fillRect(0,0,768,64);
  ink.fillStyle='#454185'; ink.fillRect(0,0,10,64);
  ink.font='bold 34px sans-serif'; ink.textBaseline='middle';
  ink.fillText(song.title.toUpperCase(),24,33,718);
  const spineMap=new T.CanvasTexture(spineCanvas);
  spineMap.colorSpace=T.SRGBColorSpace; textures.push(spineMap);
  const spine=part(root,new T.PlaneGeometry(1.78,.115),
    surface({map:spineMap,roughness:.73}),1.066,0,-.004);
  spine.rotation.set(0,Math.PI/2,-Math.PI/2,'YXZ');

  const art = new T.CanvasTexture(labelTexture(song));
  art.colorSpace = T.SRGBColorSpace;
  textures.push(art);
  const record = window.FretArtwork[song.id];
  let disposed = false;
  if (record) {
    const image = new Image();
    image.onload = () => {
      if (disposed) return;
      art.image = labelTexture(song, image); art.needsUpdate = true; redraw();
    };
    image.src = record.src;
  }
  // Disc UVs span the complete label, including the cut-out for the hub.
  function disc(radius, hole, mat, z) {
    const ring = new T.RingGeometry(hole,radius,88);
    const pos = ring.attributes.position, uv = ring.attributes.uv;
    for (let i=0; i<pos.count; i++) uv.setXY(i,.5+pos.getX(i)/(2*radius),.5+pos.getY(i)/(2*radius));
    return part(root,ring,mat,.066,0,z);
  }
  disc(.885,.1,edge,.027);
  disc(.868,.106,surface({map:art,roughness:.46,metalness:.05}),.032);
  disc(.151,.109,lacquer,.036);
  disc(.103,.076,tray,.039);
  const foilCanvas = document.createElement('canvas');
  foilCanvas.width=foilCanvas.height=256;
  const ctx=foilCanvas.getContext('2d');
  const foil=ctx.createConicGradient(0,128,128);
  ['#737b8d','#d6cfda','#93bdca','#cbb39a','#9b94bb','#c3c9cb','#737b8d'].forEach((color,i)=>foil.addColorStop(i/6,color));
  ctx.fillStyle=foil;ctx.fillRect(0,0,256,256);
  const foilMap=new T.CanvasTexture(foilCanvas); foilMap.colorSpace=T.SRGBColorSpace; textures.push(foilMap);
  const back=disc(.88,.107,surface({map:foilMap,metalness:.8,roughness:.22}),-.11);
  back.rotation.y=Math.PI;
  hinge.position.set(-1.047,0,.083);
  root.add(hinge);
  box(hinge,2.1,1.86,.022,glass,1.05,0,.004);
  rim(hinge,1.048,.012);
  for (const y of [-.84,.84]) box(hinge,.17,.075,.056,edge,.095,y,-.007);
  for (const y of [-.55,.55]) box(hinge,.035,.1,.035,edge,2.07,y,.005);
  return {root,song,dispose() {
    disposed=true;
    geometry.forEach(g=>g.dispose());materials.forEach(m=>m.dispose());textures.forEach(t=>t.dispose());
  }};
}
