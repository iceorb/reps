(function () {
  'use strict';

  const icons = {
    play: '<path d="m8 4 11 7-11 7z" fill="currentColor" stroke="none"/>',
    stop: '<rect x="6" y="6" width="10" height="10" rx="1.5" fill="currentColor" stroke="none"/>',
    loop: '<path d="m15 3 4 4-4 4M19 7H7a4 4 0 0 0-4 4m4 8-4-4 4-4M3 15h12a4 4 0 0 0 4-4"/>',
    chevron: '<path d="m6 9 5 5 5-5"/>'
  };
  const svg = name => '<svg viewBox="0 0 22 22" width="18" height="18" fill="none" stroke="currentColor" stroke-width="1.65" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">' + icons[name] + '</svg>';
  let current = null;
  const tones = ['Acoustic', 'Fingerstyle', 'Electric lead'];
  const tonePreferences = new Map();

  function preferredTone(songId) {
    let tone = tonePreferences.get(songId);
    if (!tone) {
      try { tone = localStorage.getItem('fr.guitar-tone.' + songId); } catch {}
    }
    const suggested = window.TabReader?.arrangementRating({id: songId}).guitarTone;
    return tones.includes(tone) ? tone : tones.includes(suggested) ? suggested : 'Acoustic';
  }

  function readScore(song, scoreElement, performanceNotes = '') {
    if (!scoreElement || song.type !== 'text') {
      return {reason: 'Audio playback is available for text tabs.'};
    }
    const tuning = window.Fingerings.tuningFor(song.tuning);
    const tuningReason = 'Playback needs tab strings matching standard or open C tuning.';
    if (!tuning) return {reason: tuningReason};
    const capo = Number(song.capo || 0);
    if (!Number.isInteger(capo) || capo < 0 || capo > 24) {
      return {reason: 'Audio playback needs a numeric capo position.'};
    }
    const systems = [...scoreElement.querySelectorAll('.fr-tab-system')];
    const raw = [...scoreElement.querySelectorAll('.fr-tab-original')];
    const aligned = 'Playback needs six aligned strings with fret numbers.';
    if (!systems.length || raw.some(node => /^\s*(?:[a-g][#b♭♯]?)?\s*\|?[-|]{2,}|^\s*[a-g][#b♭♯]?\s*\|/im.test(node.textContent))) {
      return {reason: aligned};
    }
    const events = [];
    const bars = [];
    for (const system of systems) {
      const chordMarks = [...system.querySelectorAll('.fr-tab-chords span')].map(label => ({
        at: parseFloat(label.style.left) / 100, name: label.textContent.trim()
      }));
      const source = system.querySelector('.fr-tab-accessible')?.textContent || '';
      const lines = source.split('\n').slice(-6);
      if (lines.length !== 6) return {reason: aligned};
      const rows = lines.map(line => /^\s*([a-g][b#♭♯]?)\s*\|([\s\S]+)\|\s*$/i.exec(line));
      if (rows.some(row => !row)) return {reason: aligned};
      if (rows.some((row, i) => row[1].toLowerCase() !== tuning.strings[5 - i].toLowerCase())) {
        return {reason: tuningReason};
      }
      if (rows.some(row => /[^0-9xX\s|\-‒−–]/.test(row[2]))) {
        return {reason: 'This section uses techniques outside numeric playback.'};
      }
      const measures = rows.map(row => row[2].split('|'));
      const total = rows[0][2].length;
      let start = 0;
      for (let i = 0; i < measures[0].length; i++) {
        const width = measures[0][i].length;
        if (!width || measures.some(parts => parts[i]?.length !== width)) return {reason: aligned};
        const onsets = new Map();
        for (let string = 0; string < 6; string++) {
          for (const token of measures[string][i].matchAll(/\d+|[xX]/g)) {
            const fret = Number(token[0]);
            if (fret > 36) return {reason: 'This section includes an unsupported fret number.'};
            if (!onsets.has(token.index)) onsets.set(token.index, []);
            onsets.get(token.index).push({string, pitch: Number.isNaN(fret) ? null : tuning.pitches[5 - string] + capo + fret});
          }
        }
        const columns = [...onsets.keys()].sort((a, b) => a - b);
        const evenlySpaced = width > 2 && (width - 2) % 3 === 0 && columns.every(col => (col - 1) % 3 === 0);
        const barIndex = bars.length;
        for (const col of columns) {
          const within = evenlySpaced ? (col - 1) / (width - 2) : col / width;
          events.push({at: barIndex + within, notes: onsets.get(col)});
        }
        const first = evenlySpaced ? 1.5 : 0.5;
        bars.push({
          element: system.querySelector('.fr-tab-bars'), chordMarks,
          from: (start + first) / total, length: (evenlySpaced ? width - 2 : width) / total
        });
        start += width + 1;
      }
    }
    const cue = /(?:^|[.;!?]\s+)\s*(?:lightly\s+|back to\s+)?palm[- ]mute(?:d)?\b[^.;!?\n]*/im.exec(performanceNotes);
    if (cue) {
      const bassOnly = /bass|riff/i.test(cue[0]);
      events.forEach((event, index) => {
        const next = events[index + 1]?.at ?? bars.length;
        if (next - event.at <= .125001) {
          for (const note of event.notes) {
            if (note.pitch !== null && (!bassOnly || note.string >= 3)) note.palmMuted = true;
          }
        }
      });
    }
    return {events, bars};
  }

  function updateButton(player) {
    const label = player.loading ? 'Cancel loading guitar' : player.playing ? 'Stop playback' : 'Play section';
    player.playButton.querySelector('.fr-audio-disc').innerHTML = svg(player.playing || player.loading ? 'stop' : 'play');
    player.playButton.querySelector('.fr-audio-label').textContent = player.loading ? 'Loading guitar…' : label;
    player.playButton.setAttribute('aria-label', label);
    player.playButton.title = label;
    player.throughButton.hidden = player.loading || player.playing || player.sequence.length < 2;
    player.container.querySelector('.fr-audio-loop').disabled = player.playing && player.through;
    player.onState?.(player.playing);
  }

  function stop(player, decay = .009) {
    player.startID++;
    player.loading = false;
    player.playing = false;
    player.pattern?.setActive(false);
    clearInterval(player.interval);
    player.interval = null;
    cancelAnimationFrame(player.frame);
    if (player.sampler) player.sampler.releaseAll(player.context.currentTime, decay);
    player.activeDiagram?.classList.remove('sounding');
    player.activeDiagram = null;
    player.activeChord = null;
    player.cursor?.remove();
    player.cursor = null;
    updateButton(player);
  }

  function barDuration(player) {
    const [beats, unit] = (String(player.song.meter || '4/4').match(/^(\d{1,2})\/(\d{1,2})$/) || [0, 4, 4]).slice(1).map(Number);
    const compound = unit === 8 && beats >= 6 && beats % 3 === 0;
    const tempo = Number(player.getBpm?.()) || Number(player.song.bpm) || 90;
    return (60 / Math.max(20, Math.min(350, tempo))) * (beats || 4) / (compound ? 3 : 1) / Number(player.speed.value);
  }

  function position(player, now) {
    return player.originBar + (now - player.originTime) / player.duration;
  }

  function schedule(player) {
    if (!player.playing || player.context.state !== 'running') return;
    const now = player.context.currentTime;
    const progress = position(player, now);
    const duration = barDuration(player);
    if (duration !== player.duration) {
      player.originBar = progress;
      player.originTime = now;
      player.duration = duration;
    }
    const {events, bars} = player.score;
    if (progress >= bars.length * (player.lastCycle + 1)) {
      stop(player, .08);
      return;
    }
    while (events.length && player.cycle <= player.lastCycle) {
      const event = events[player.next];
      const eventBar = player.cycle * bars.length + event.at;
      const time = player.originTime + (eventBar - player.originBar) * duration;
      if (time > now + 0.10) break;
      if (time >= now - 0.03) {
        player.sampler.strike(event, Math.max(now + .002, time), player.beatsPerBar, Math.max(now, time));

      }
      player.next++;
      if (player.next === events.length) { player.next = 0; player.cycle++; }
    }
  }

  function draw(player) {
    if (!player.playing) return;
    const bars = player.score.bars;
    const progress = Math.max(0, position(player, player.context.currentTime)) % bars.length;
    const bar = bars[Math.floor(progress)];
    if (player.through && bar && player.section !== bar.section) {
      player.section = bar.section;
      player.onSection?.(bar.section);
    }
    if (bar?.element) {
      if (!player.cursor) {
        player.cursor = document.createElement('i');
        player.cursor.className = 'fr-audio-cursor';
        player.cursor.setAttribute('aria-hidden', 'true');
      }
      if (player.cursor.parentNode !== bar.element) bar.element.append(player.cursor);
      const x = bar.from + (progress % 1) * bar.length;
      const mark = bar.chordMarks.filter(chord => chord.at <= x + .001).pop();
      if (mark && (player.activeChord !== mark.name || !player.activeDiagram?.isConnected)) {
        player.activeDiagram?.classList.remove('sounding');
        player.activeChord = mark.name;
        player.activeDiagram = [...document.querySelectorAll('#chord-fingerings figure')]
          .find(figure => figure.querySelector('figcaption').textContent === mark.name);
        player.activeDiagram?.classList.add('sounding');
      }
      player.cursor.style.left = (Math.min(1, x) * 100) + '%';
      const system = bar.element.closest('.fr-tab-system');
      if (system?.scrollWidth > system?.clientWidth) {
        const pos = bar.element.offsetLeft + bar.element.offsetWidth * x;
        if (pos - system.scrollLeft > system.clientWidth - 12 || pos < system.scrollLeft) {
          system.scrollLeft = Math.max(0, pos - system.clientWidth * 0.2);
        }
      }
    }
    player.frame = requestAnimationFrame(() => draw(player));
  }

  async function togglePlay(player, through = false) {
    if (player.playing || player.loading) { stop(player); return; }
    const Context = window.AudioContext || window.webkitAudioContext;
    if (!Context) { player.notify?.('Audio is unavailable in this browser.'); return; }
    const startID = ++player.startID;
    try {
      player.through = through;
      player.section = undefined;
      player.score = player.sequence[0];
      if (through) {
        const events = [], bars = [];
        for (const [section, score] of player.sequence.entries()) {
          if (score.reason) {
            player.notify?.('Playback ends before “' + player.song.sections[player.song.sections.length - player.sequence.length + section].name + '”. Its tab has no supported timing.');
            break;
          }
          const offset = bars.length;
          for (const event of score.events) events.push({...event, at: event.at + offset});
          score.bars.forEach((bar, local) => bars.push({...bar, section, local}));
        }
        player.score = {events, bars};
      }
      player.loading = true;
      updateButton(player);
      if (!player.context) {
        const ctx = player.context = new Context();
        const out = player.output = ctx.createDynamicsCompressor();
        out.threshold.value = -10;
        out.knee.value = 8;
        out.ratio.value = 3;
        const analyser=player.analyser=ctx.createAnalyser();
        analyser.fftSize=2048;
        analyser.smoothingTimeConstant=.72;
        player.spectrum=new Uint8Array(analyser.frequencyBinCount);
        player.bands=new Float32Array(24);
        player.sampler = new window.RepsGuitarSampler(ctx, out);
        out.connect(analyser);
        analyser.connect(ctx.destination);
      }
      const resumed = player.context.state === 'running' ? Promise.resolve() : player.context.resume();
      const [, fallback] = await Promise.all([resumed, player.sampler.setTone(player.tone)]);
      if (current !== player || startID !== player.startID) return;
      if (fallback) player.notify?.('Using the acoustic backup recordings. The selected instrument will retry on next play.');
      player.loading = false;
      player.playing = true;
      updateButton(player);
      player.next = 0;
      player.cycle = 0;
      player.lastCycle = player.looping && !through ? Infinity : 0;
      player.originBar = 0;
      player.originTime = player.context.currentTime + .045;
      player.duration = barDuration(player);
      player.pattern?.setActive(true);
      schedule(player);
      player.interval = setInterval(() => schedule(player), 30);
      draw(player);
    } catch {
      if (current === player && startID === player.startID) {
        stop(player);
        player.notify?.('Playback could not start. Try the play button again.');
      }
    }
  }

  function unmount() {
    if (!current) return;
    const player = current;
    current = null;
    if (player.playButton) stop(player);
    player.sampler?.dispose();
    player.pattern?.destroy();
    player.controller.abort();
    if (player.context && player.context.state !== 'closed') player.context.close().catch(() => {});
    player.container.replaceChildren();
  }

  function mount(container, {song, scoreElement, score, sequence, onSection, onState, getBpm, notify}) {
    unmount();
    const player = current = {
      song, container, getBpm, notify, onState, tone: preferredTone(song.id), startID:0, loading:false, score: score ?? readScore(song, scoreElement),
      controller: new AbortController(), playing: false, looping: false
    };
    const [beats, unit] = (String(song.meter || '4/4').match(/^(\d{1,2})\/(\d{1,2})$/) || [0,4,4]).slice(1).map(Number);
    player.beatsPerBar = unit === 8 && beats >= 6 && beats % 3 === 0 ? beats / 3 : beats;
    player.sequence = sequence ?? [player.score];
    player.onSection = onSection;
    if (player.score.reason) {
      const message = document.createElement('p');
      message.className = 'fr-audio-unavailable';
      message.textContent = player.score.reason;
      container.replaceChildren(message);
      return;
    }
    container.innerHTML = '<div class="fr-audio-visual"><canvas aria-hidden="true"></canvas></div><div class="fr-audio-controls" role="group" aria-label="Section playback">' +
      '<button class="fr-audio-play" type="button" title="Play this section"><span class="fr-audio-disc"></span><span class="fr-audio-label"></span></button>' +
      '<button type="button" class="fr-audio-through" title="Play from this section to the end">Play through</button>' +
      '<div class="fr-audio-options"><button class="fr-audio-loop" type="button" aria-label="Loop section" aria-pressed="false" title="Loop section">' + svg('loop') + '<span>Loop</span></button>' +
      '<label class="fr-audio-speed"><select aria-label="Playback speed"><option value=".5">0.5×</option><option value=".75">0.75×</option><option value="1" selected>1×</option></select>' + svg('chevron') + '</label></div></div>';
    player.pattern=FretPattern.mount(container.querySelector('canvas'),()=>{
      if(!player.playing || !player.analyser)return {seconds:0};
      const {analyser,context,spectrum,bands}=player;
      analyser.getByteFrequencyData(spectrum);
      for(let i=0;i<bands.length;i++){
        const bin=hz=>Math.min(spectrum.length-1,Math.floor(hz*analyser.fftSize/context.sampleRate));
        const lo=bin(75*64**(i/bands.length)),hi=bin(75*64**((i+1)/bands.length));
        let peak=0;
        for(let j=lo;j<=hi;j++)peak=Math.max(peak,spectrum[j]);
        bands[i]=peak/255;
      }
      return {seconds:Math.max(0,context.currentTime-player.originTime),bands};
    });
    player.playButton = container.querySelector('.fr-audio-play');
    player.throughButton = container.querySelector('.fr-audio-through');
    player.speed = container.querySelector('.fr-audio-speed select');
    const toneLabel = document.createElement('label');
    toneLabel.className = 'fr-audio-tone';
    toneLabel.innerHTML = '<select aria-label="Guitar tone"></select>' + svg('chevron');
    const toneSelect = toneLabel.querySelector('select');
    for (const tone of tones) toneSelect.add(new Option(tone, tone));
    toneSelect.value = player.tone;
    container.querySelector('.fr-audio-options').append(toneLabel);
    const baseTempo = () => Number(player.getBpm?.()) || Number(song.bpm) || 90;
    const speedMenu = player.speed;
    const exact = new Option('Set BPM…', 'custom');
    speedMenu.add(exact);
    let activeRate = Number(speedMenu.value);
    let customOption;
    const tempoDialog = document.createElement('dialog');
    tempoDialog.className = 'audio-tempo-dialog';
    tempoDialog.setAttribute('aria-label', 'Section tempo');
    tempoDialog.innerHTML = '<form><label>Section tempo (BPM)<input type="number" min="20" max="350" step="1" required inputmode="numeric"></label>' +
      '<div><button type="button">Cancel</button><button type="submit">Apply</button></div></form>';
    container.append(tempoDialog);
    const bpmField = tempoDialog.querySelector('input');
    function updateTempoLabels() {
      for (const option of speedMenu.options) {
        if (option === exact) continue;
        const rate = Number(option.value);
        option.textContent = Math.round(baseTempo() * rate) + ' BPM · ' + Number(rate.toFixed(2)) + '×';
      }
    }
    updateTempoLabels();
    const tempoEvents = {signal: player.controller.signal};
    document.addEventListener('practice-tempo', updateTempoLabels, tempoEvents);
    speedMenu.addEventListener('change', () => {
      if (speedMenu.value !== exact.value) {
        activeRate = Number(speedMenu.value);
        return;
      }
      speedMenu.value = Array.from(speedMenu.options).find(option => Number(option.value) === activeRate).value;
      bpmField.value = Math.round(baseTempo() * activeRate);
      tempoDialog.showModal();
      bpmField.select();
    }, tempoEvents);
    tempoDialog.querySelector('[type=button]').onclick = () => tempoDialog.close();
    tempoDialog.querySelector('form').onsubmit = event => {
      event.preventDefault();
      customOption?.remove();
      activeRate = bpmField.valueAsNumber / baseTempo();
      let selected = Array.from(speedMenu.options).find(option => Number(option.value) === activeRate);
      if (!selected) {
        customOption = selected = new Option('', String(activeRate));
        speedMenu.add(selected, exact);
      }
      speedMenu.value = selected.value;
      updateTempoLabels();
      tempoDialog.close();
    };
    const loop = container.querySelector('.fr-audio-loop');
    const options = {signal: player.controller.signal};
    toneSelect.addEventListener('change', async () => {
      player.tone = toneSelect.value;
      tonePreferences.set(song.id, player.tone);
      try { localStorage.setItem('fr.guitar-tone.' + song.id, player.tone); } catch {}
      if (player.loading) {
        const through = player.through;
        stop(player);
        await togglePlay(player, through);
      } else if (player.playing) {
        const tone = player.tone;
        try {
          const fallback = await player.sampler.setTone(tone);
          if (fallback && current === player && player.tone === tone) player.notify?.('Using the acoustic backup recordings.');
        } catch {
          if (current === player && player.tone === tone) player.notify?.('Could not load that guitar sound. Try again.');
        }
      }
    }, options);
    updateButton(player);
    player.playButton.addEventListener('click', () => togglePlay(player), options);
    player.throughButton.addEventListener('click', () => togglePlay(player, true), options);
    loop.addEventListener('click', () => {
      player.looping = !player.looping;
      loop.setAttribute('aria-pressed', String(player.looping));
      if (player.playing && player.duration) {
        const bar = Math.max(0, position(player, player.context.currentTime));
        player.lastCycle = player.looping ? Infinity : Math.floor(bar / player.score.bars.length);
      }
    }, options);
    document.addEventListener('visibilitychange', () => { if (document.hidden && player.playing) stop(player); }, options);
    window.addEventListener('pagehide', () => stop(player), options);
  }

  function currentBar() {
    if (!current?.playing || !current.duration) return null;
    const index = Math.floor(Math.max(0, position(current, current.context.currentTime)) % current.score.bars.length);
    return 1 + (current.score.bars[index].local ?? index);
  }
  window.TabPlayback = Object.freeze({mount, unmount, readScore, currentBar, isPlaying: () => !!current?.playing,
    isLooping: () => !!current?.playing && !!current.looping,
    toggle() { if (current?.playButton) togglePlay(current); }
  });
})();
