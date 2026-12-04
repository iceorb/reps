(() => {
  // Low E to high e. Finger numbers run from index (1) to little finger (4).
  const voicings = {
    C:['x32010','032010'], D:['xx0232','000132'], E:['022100','023100'],
    F:['133211','134211'], G:['320003','320004'], A:['x02220','001230'],
    B:['x24442','013331'], Bb:['x13331','013331'], Eb:['x68886','013331'],
    Am:['x02210','002310'], Bm:['x24432','013421'], Cm:['x35543','013421'],
    Dm:['xx0231','000231'], Em:['022000','023000'], Fm:['133111','134111'],
    Gm:['355333','134111'], A7:['x02020','002030'], B7:['x21202','021304'],
    C7:['x32310','032410'], D7:['xx0212','000213'], E7:['020100','020100'],
    G7:['320001','320001'], Am7:['x02010','002010'], Em7:['020000','020000'],
    Cm6:['x31213','031214'], Csus4:['x33011','034011'], F7:['131211','131211'],
    'F/G':['3x3211','304211'], 'Dmaj7':['xx0222','000111'], 'Gmaj7':['320002','310002'], 'Gm(maj7)':['3x0332','200341'],
    'D9sus4':['xx0010','000010'], 'Eaug':['032110','032110'], 'Em/A':['x02000','002000'],
    'F#m7':['242222','131111'], 'Bdim7/F':['1x0101','100203'], 'Em9':['020002','020001'],
    'A6':['x02222','001111'], 'F#7':['242322','131211'], 'Amaj7':['x02120','002130'],
    'C#m7':['x46454','013121'], 'C#m':['x46654','013421'],
    'G#':['466544','134211'], 'G#/C':['x311xx','021100'],
    'C#sus4':['x46674','012341'], 'F#5':['244xxx','134000'],
    Bsus4:['x24452','012341'], 'A/E':['002220','001230'],
    'F#':['244322','134211'], 'F#m':['244222','134111']
  };
  const standard = {strings:['E','A','D','G','B','e'], pitches:[40,45,50,55,59,64], voicings};
  const openC = {
    strings:['C','G','C','G','C','e'], pitches:[36,43,48,55,60,64],
    voicings:{C:['000000','000000'], G:['x024xx','001300'], Am:['x24x00','013000'], 'C/F':['5x0000','100000']}
  };
  function tuningFor(text) {
    const name = String(text || '').toLowerCase().replace(/[\s-]/g, '');
    switch (name) {
      case '': case 'standard': case 'standardtuning': case 'eadgbe':
      case 'standard(eadgbe)': case 'standardtuning(eadgbe)': case 'standardeadgbe': case 'standardtuningeadgbe':
        return standard;
      case 'openc': case 'openctuning': case 'cgcgce': case 'openc(cgcgce)': case 'openctuning(cgcgce)':
        return openC;
      default:
        return null;
    }
  }
  function frets(name, tuning = standard) {
    return Array.from(tuning.voicings[name][0], c => c === 'x' ? -1 : Number(c));
  }
  function diagram(name, tuning) {
    const positions = frets(name, tuning), fingers = tuning.voicings[name][1];
    const held = positions.filter(f => f>0), base = Math.max(...held)>4 ? Math.min(...held) : 1;
    const x = i => 21+i*12, y = fret => 25+(fret-base+.5)*15;
    let art = '<g stroke="#8d8d8d" stroke-width="1">';
    for(let i=0;i<6;i++) art += '<path d="M'+x(i)+' 25v60"/>';
    for(let i=0;i<=4;i++) art += '<path d="M21 '+(25+i*15)+'h60" stroke-width="'+(i===0 && base===1 ? 3 : 1)+'"/>';
    art += '</g>';
    if(base>1) art += '<text x="8" y="36" fill="#c6c6c6">'+base+'</text>';
    for(let i=0;i<6;i++){
      const f=positions[i];
      if(f<=0) art += '<text x="'+x(i)+'" y="18" fill="#c6c6c6">'+(f===0?'○':'×')+'</text>';
      else art += '<circle cx="'+x(i)+'" cy="'+y(f)+'" r="6.2" fill="#dedede"/><text x="'+x(i)+'" y="'+(y(f)+3.1)+'" font-size="9" font-weight="700" fill="#111111">'+fingers[i]+'</text>';
    }
    const alt = positions.map((f,i)=>tuning.strings[i]+' '+(f<0?'muted':f===0?'open':'fret '+f+' finger '+fingers[i])).join(', ');
    return '<figure><figcaption>'+name+'</figcaption><svg viewBox="0 0 97 90" text-anchor="middle" font-size="11" aria-label="'+name+': '+alt+'" role="img">'+art+'</svg></figure>';
  }
  function show(target, score, song) {
    const names = [...score.querySelectorAll('.fr-tab-chords span, .fr-guide-chord')].map(el=>el.textContent.trim().replaceAll('♭','b').replaceAll('♯','#'));
    const tuning = tuningFor(song.tuning);
    const supported = tuning ? [...new Set(names)].filter(name => Object.hasOwn(tuning.voicings,name)) : [];
    target.hidden = supported.length === 0;
    target.innerHTML = target.hidden ? '' : '<h3>Chord fingerings</h3><div class="fingering-shapes">'+supported.map(name => diagram(name, tuning)).join('')+'</div><p>Lowest string on the left · ○ open · × mute · 1–4 index to pinky'+(Number(song.capo)>0?' · Frets from capo '+Number(song.capo):'')+'</p>';
  }
  window.Fingerings = {frets,show,tuningFor};
})();
