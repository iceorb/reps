(function () {
  'use strict';

  const pitches = [64, 59, 55, 50, 45, 40];
  const tuning = ['e', 'b', 'g', 'd', 'a', 'e'];
  const icons = {
    play: '<path d="m8 4 11 7-11 7z" fill="currentColor" stroke="none"/>',
    stop: '<rect x="6" y="6" width="10" height="10" rx="1.5" fill="currentColor" stroke="none"/>',
    loop: '<path d="m15 3 4 4-4 4M19 7H7a4 4 0 0 0-4 4m4 8-4-4 4-4M3 15h12a4 4 0 0 0 4-4"/>',
    chevron: '<path d="m6 9 5 5 5-5"/>'
  };
  const svg = name => '<svg viewBox="0 0 22 22" width="18" height="18" fill="none" stroke="currentColor" stroke-width="1.65" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">' + icons[name] + '</svg>';
  let current = null;

  function readScore(song, scoreElement) {
    if (!scoreElement || song.type !== 'text') {
      return {reason: 'Audio playback is available for text tabs.'};
    }
    if (!/^(standard(?: tuning)?(?: \(?e\s*a\s*d\s*g\s*b\s*e\)?)?|e[\s-]*a[\s-]*d[\s-]*g[\s-]*b[\s-]*e)$/i.test(String(song.tuning || 'Standard'))) {
      return {reason: 'Audio playback uses standard tuning.'};
    }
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
      const source = system.querySelector('.fr-tab-accessible')?.textContent || '';
      const lines = source.split('\n').slice(-6);
      if (lines.length !== 6) return {reason: aligned};
      const rows = lines.map(line => /^\s*([a-g][b#♭♯]?)\s*\|([\s\S]+)\|\s*$/i.exec(line));
      if (rows.some(row => !row)) return {reason: aligned};
      if (rows.some((row, i) => row[1].toLowerCase() !== tuning[i])) {
        return {reason: 'Audio playback uses standard tuning.'};
      }
      if (rows.some(row => /[^0-9\s|\-‒−–]/.test(row[2]))) {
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
          for (const token of measures[string][i].matchAll(/\d+/g)) {
            const fret = Number(token[0]);
            if (fret > 36) return {reason: 'This section includes an unsupported fret number.'};
            if (!onsets.has(token.index)) onsets.set(token.index, []);
            onsets.get(token.index).push(pitches[string] + capo + fret);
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
          element: system.querySelector('.fr-tab-bars'),
          from: (start + first) / total, length: (evenlySpaced ? width - 2 : width) / total
        });
        start += width + 1;
      }
    }
    return events.length ? {events, bars} : {reason: 'This section has no fret numbers to play.'};
  }

  function pluck(player, pitch, when, length) {
    const ctx = player.context;
    const source = ctx.createOscillator();
    const gain = ctx.createGain();
    const tone = ctx.createBiquadFilter();
    source.setPeriodicWave(player.wave);
    const hz = 440 * 2 ** ((pitch - 69) / 12);
    source.frequency.value = hz;
    tone.type = 'lowpass';
    tone.Q.value = 0.5;
    tone.frequency.setValueAtTime(Math.min(10000, hz * 12), when);
    tone.frequency.exponentialRampToValueAtTime(Math.min(5500, hz * 2.3), when + length);
    gain.gain.setValueAtTime(0.0001, when);
    gain.gain.exponentialRampToValueAtTime(0.065, when + 0.005);
    gain.gain.exponentialRampToValueAtTime(0.025, when + 0.08);
    gain.gain.exponentialRampToValueAtTime(0.0001, when + length);
    source.connect(tone);
    tone.connect(gain);
    gain.connect(ctx.destination);
    player.voices.add(source);
    source.onended = () => {
      player.voices.delete(source);
      source.disconnect();
      gain.disconnect();
      tone.disconnect();
    };
    source.start(when);
    source.stop(when + length + 0.01);
  }

  function updateButton(player) {
    const label = player.playing ? 'Stop playback' : 'Play section';
    player.playButton.querySelector('.fr-audio-disc').innerHTML = svg(player.playing ? 'stop' : 'play');
    player.playButton.querySelector('.fr-audio-label').textContent = label;
    player.playButton.setAttribute('aria-label', label);
    player.playButton.title = label;
  }

  function stop(player) {
    player.playing = false;
    clearInterval(player.interval);
    player.interval = null;
    cancelAnimationFrame(player.frame);
    for (const voice of player.voices) {
      try { voice.stop(); } catch { /* This note already decayed. */ }
    }
    player.voices.clear();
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
      stop(player);
      return;
    }
    while (player.cycle <= player.lastCycle) {
      const event = events[player.next];
      const eventBar = player.cycle * bars.length + event.at;
      const time = player.originTime + (eventBar - player.originBar) * duration;
      if (time > now + 0.10) break;
      if (time >= now - 0.03) {
        event.notes.forEach(pitch => pluck(player, pitch, Math.max(now + 0.002, time), Math.max(0.28, Math.min(1.15, duration * 0.65))));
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
    if (bar?.element) {
      if (!player.cursor) {
        player.cursor = document.createElement('i');
        player.cursor.className = 'fr-audio-cursor';
        player.cursor.setAttribute('aria-hidden', 'true');
      }
      if (player.cursor.parentNode !== bar.element) bar.element.append(player.cursor);
      const x = bar.from + (progress % 1) * bar.length;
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

  async function togglePlay(player) {
    if (player.playing) { stop(player); return; }
    const Context = window.AudioContext || window.webkitAudioContext;
    if (!Context) { player.notify?.('Audio is unavailable in this browser.'); return; }
    try {
      player.playing = true;
      updateButton(player);
      if (!player.context) {
        const ctx = player.context = new Context();
        const overtones = [0, 1, .53, .28, .17, .1, .065, .035, .02];
        player.wave = ctx.createPeriodicWave(new Float32Array(overtones.length), new Float32Array(overtones));
      }
      if (player.context.state !== 'running') await player.context.resume();
      if (current !== player || !player.playing || player.interval) return;
      player.next = 0;
      player.cycle = 0;
      player.lastCycle = player.looping ? Infinity : 0;
      player.originBar = 0;
      player.originTime = player.context.currentTime + .045;
      player.duration = barDuration(player);
      schedule(player);
      player.interval = setInterval(() => schedule(player), 30);
      draw(player);
    } catch {
      if (current === player) {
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
    player.controller.abort();
    if (player.context && player.context.state !== 'closed') player.context.close().catch(() => {});
    player.container.replaceChildren();
  }

  function mount(container, {song, scoreElement, getBpm, notify}) {
    unmount();
    const player = current = {
      song, container, getBpm, notify, voices: new Set(), score: readScore(song, scoreElement),
      controller: new AbortController(), playing: false, looping: false
    };
    if (player.score.reason) {
      const message = document.createElement('p');
      message.className = 'fr-audio-unavailable';
      message.textContent = player.score.reason;
      container.replaceChildren(message);
      return;
    }
    container.innerHTML = '<div class="fr-audio-controls" role="group" aria-label="Section playback">' +
      '<button class="fr-audio-play" type="button" title="Play this section"><span class="fr-audio-disc"></span><span class="fr-audio-label"></span></button>' +
      '<div class="fr-audio-options"><button class="fr-audio-loop" type="button" aria-label="Loop section" aria-pressed="false" title="Loop section">' + svg('loop') + '<span>Loop</span></button>' +
      '<label class="fr-audio-speed"><select aria-label="Playback speed"><option value=".5">0.5×</option><option value=".75">0.75×</option><option value="1" selected>1×</option></select>' + svg('chevron') + '</label></div></div>';
    player.playButton = container.querySelector('.fr-audio-play');
    player.speed = container.querySelector('select');
    const loop = container.querySelector('.fr-audio-loop');
    const options = {signal: player.controller.signal};
    updateButton(player);
    player.playButton.addEventListener('click', () => togglePlay(player), options);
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

  window.TabPlayback = Object.freeze({mount, unmount});
})();
