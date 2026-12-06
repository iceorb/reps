(() => {
  'use strict';

  const TIMER_KEY = 'fretroom.practice-timer.v1';
  const SETTINGS_KEY = 'fretroom.practice-tools.v1';
  const MIN_BPM = 30;
  const MAX_BPM = 300;
  const minute = 60000;
  const icons = {
    timer: '<circle cx="12" cy="14" r="7.3"/><path d="M12 10v4l2.5 1.5M9.5 2.5h5M12 3v3m5.3 2 1.9-1.9"/>',
    metro: '<path d="M8 3h5l5 17H4L8 3Z"/><path d="m10.2 16.7 7.6-11.3M15.8 5.3l2.7 1.8M7 17h5"/>',
    play: '<path d="m8 5 10 7-10 7Z" fill="currentColor" stroke="none"/>',
    pause: '<path d="M7 5h4v14H7zM14 5h4v14h-4z" fill="currentColor" stroke="none"/>',
    stop: '<rect x="6.5" y="6.5" width="11" height="11" rx="1.5" fill="currentColor" stroke="none"/>',
    adjust: '<path d="M4 7h8m4 0h4M4 17h3m4 0h9"/><circle cx="14" cy="7" r="2"/><circle cx="9" cy="17" r="2"/>',
    minus: '<path d="M5 12h14"/>',
    plus: '<path d="M5 12h14M12 5v14"/>'
  };
  const icon = name => '<svg aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.65" stroke-linecap="round" stroke-linejoin="round">' + icons[name] + '</svg>';
  const clamp = (value, min, max) => Math.max(min, Math.min(max, Math.round(value)));
  const read = (key, fallback) => {
    try { return JSON.parse(localStorage.getItem(key)) || fallback; }
    catch { return fallback; }
  };
  const write = (key, value) => {
    try { localStorage.setItem(key, JSON.stringify(value)); }
    catch { /* Storage may be temporarily unavailable in private browsing. */ }
  };

  let container = null;
  let pattern = null, patternState;
  let dailyDrill;
  let song = null;
  let callbacks = {};
  let state = read(TIMER_KEY, { timer: null, pending: [] });
  if (!Array.isArray(state.pending)) state.pending = [];
  let settings = read(SETTINGS_KEY, { minutes: 15, tempos: {} });
  let ticker = null;
  let bpm = 90;
  let meter = { beats: 4, unit: 4 };
  let taps = [];
  let audio = null;
  let playing = false;
  let beatIndex = 0;
  let nextBeatAt = 0;
  let scheduler = null;
  let visualTimers = new Set();
  let oscillators = new Set();
  let delivering = false;
  let smartCleanup, miniFrame, lastClickTime = -Infinity;
  let metroDialog, metroOpener;
  const header = document.querySelector('.deck-nav');
  const metroSlot = document.getElementById('deck-metro');
  metroSlot.addEventListener('click', handleClick);
  function positionMini() {
    const card = find('.pt-metronome'), mini = find('.pt-mini');
    miniFrame = null;
    if (!mini || !card) return;
    mini.hidden = !!metroDialog || card.getBoundingClientRect().bottom > header.getBoundingClientRect().bottom + 1;
    const parent = mini.hidden ? (metroDialog?.parentElement ?? card.parentElement) : metroSlot;
    if (mini.parentElement !== parent) parent.append(mini);
  }
  function queueMini() { miniFrame ??= requestAnimationFrame(positionMini); }
  function openMetro(opener) {
    const card = find('.pt-metronome');
    if (!card || metroDialog) return;
    metroOpener = opener;
    metroDialog = document.createElement('dialog');
    metroDialog.className = 'pt-metro-dialog';
    metroDialog.setAttribute('aria-label', 'Metronome');
    card.before(metroDialog);
    metroDialog.append(card);
    const back = card.querySelector('[data-pt="expand"]');
    back.textContent = 'Back to score';
    metroDialog.addEventListener('cancel', event => {
      event.preventDefault();
      closeMetro();
    });
    window.SmartPractice.placeIndicator(card.querySelector('.pt-metro-toggle'));
    metroDialog.showModal();
    back.focus({preventScroll: true});
    positionMini();
  }

  function closeMetro(restoreFocus = true) {
    if (!metroDialog) return;
    const card = metroDialog.querySelector('.pt-metronome');
    window.SmartPractice.placeIndicator(null);
    metroDialog.close();
    metroDialog.replaceWith(card);
    metroDialog = null;
    const expand = card.querySelector('[data-pt="expand"]');
    expand.textContent = 'Expand';
    positionMini();
    if (restoreFocus) (metroOpener?.getClientRects().length ? metroOpener : expand).focus({preventScroll: true});
    metroOpener = null;
  }

  const find = selector => container?.querySelector(selector) || metroSlot.querySelector(selector);
  const saveTimer = () => write(TIMER_KEY, state);
  const minutes = () => clamp(Number(settings.minutes) || 15, 1, 240);
  const remaining = (timer, now = Date.now()) =>
    timer.deadline ? Math.max(0, timer.deadline - now) : timer.remainingMs;

  const stopwatchElapsed = (timer, now = Date.now()) =>
    timer.elapsedMs + (timer.resumedAt ? Math.max(0, now - timer.resumedAt) : 0);

  function manualSnapshot(now) {
    const {timer, pending} = state;
    if (!timer) return {pending};
    const elapsed = timer.kind === 'stopwatch' ? stopwatchElapsed(timer, now) : timer.durationMs - remaining(timer, now);
    const endedAt = Math.min(now, timer.deadline || now);
    return {pending, running:!!(timer.resumedAt || timer.deadline > now),
      row:{id:timer.id, seconds:Math.floor(elapsed/1000), endedAt}};
  }

  function applySettings(change) {
    settings = { ...read(SETTINGS_KEY, settings), ...change };
    write(SETTINGS_KEY, settings);
  }

  async function deliverSessions() {
    if (delivering || !callbacks.onSession) return;
    delivering = true;
    try {
      while (state.pending.length && callbacks.onSession) {
        const entry = state.pending[0];
        try {
          await callbacks.onSession(entry);
        } catch {
          callbacks.notify?.('Session log unavailable. Return to the practice room to retry.');
          return;
        }
        state.pending = state.pending.filter(item => item.id !== entry.id);
        saveTimer();
        callbacks.notify?.('Practice session saved.');
      }
    } finally {
      delivering = false;
    }
  }

  function finishSession(completed = false) {
    const timer = state.timer;
    if (!timer) return;
    const end = completed ? timer.deadline : Date.now();
    const elapsed = timer.kind === 'stopwatch' ? stopwatchElapsed(timer, end) : timer.durationMs - remaining(timer, end);
    state.timer = null;
    if (elapsed > 0) {
      state.pending.push({
        id: timer.id,
        songId: timer.songId,
        songTitle: timer.songTitle,
        startedAt: new Date(timer.startedAt).toISOString(),
        endedAt: new Date(end).toISOString(),
        seconds: Math.max(1, Math.round(elapsed / 1000)),
        ...(timer.drill ? {drill: timer.drill, source: 'timer'} : {})
      });
    }
    saveTimer();
    clearInterval(ticker);
    ticker = null;
    updateClock();
    deliverSessions();
  }

  function checkTime() {
    if (state.timer?.deadline && state.timer.deadline <= Date.now()) {
      finishSession(true);
    } else {
      updateClock();
    }
  }

  function scheduleClock() {
    clearInterval(ticker);
    ticker = null;
    checkTime();
    if (state.timer?.deadline || state.timer?.resumedAt) ticker = setInterval(checkTime, 250);
  }

  function toggleTimer(drill) {
    const now = Date.now();
    const timer = state.timer;
    if (!timer) {
      const durationMs = drill ? DailyDrills.seconds * 1000 : minutes() * minute;
      state.timer = {
        id: globalThis.crypto?.randomUUID?.() || 'session-' + now + '-' + Math.random().toString(36).slice(2),
        songId: song.id,
        songTitle: song.title,
        startedAt: now,
        ...(drill && {drill}),
        ...(callbacks.stopwatch && !drill
          ? {kind: 'stopwatch', elapsedMs: 0, resumedAt: now}
          : {durationMs, remainingMs: durationMs, deadline: now + durationMs})
      };
    } else if (timer.kind === 'stopwatch') {
      if (timer.resumedAt) {
        timer.elapsedMs = stopwatchElapsed(timer, now);
        timer.resumedAt = null;
      } else timer.resumedAt = now;
    } else if (timer.deadline) {
      if (timer.deadline <= now) return finishSession(true);
      timer.remainingMs = remaining(timer, now);
      timer.deadline = null;
    } else {
      timer.deadline = now + timer.remainingMs;
    }
    closeSettings();
    saveTimer();
    scheduleClock();
  }

  function updateClock() {
    const display = find('.pt-clock');
    if (!display) return;
    const timer = state.timer;
    find('.pt-timer').hidden = DailyDrills.isCourse(song?.id) && (!timer || (timer.songId === song.id && !!timer.drill));
    const stopwatch = timer ? timer.kind === 'stopwatch' : !!callbacks.stopwatch;
    const running=Boolean(timer?.resumedAt || timer?.deadline);
    const stateKey=timer ? timer.id + (running ? '-running' : '-paused') : 'idle';
    if (stateKey !== patternState) {
      patternState=stateKey;
      pattern?.setActive(running);
      pattern?.refresh();
    }
    const total = stopwatch ? Math.floor((timer ? stopwatchElapsed(timer) : 0) / 1000)
      : Math.ceil((timer ? remaining(timer) : minutes() * minute) / 1000);
    dailyDrill?.update(timer, timer?.drill ? Math.floor((timer.durationMs - remaining(timer)) / 1000) : 0);
    display.setAttribute('aria-label', stopwatch ? 'Elapsed practice time' : 'Time remaining');
    find('.pt-timer-title').textContent = stopwatch ? 'Session stopwatch' : 'Practice timer';
    find('.pt-timer-song').textContent = timer ? timer.songTitle : song.title;
    const text = String(Math.floor(total / 60)).padStart(2, '0') + ':' + String(total % 60).padStart(2, '0');
    if (display.textContent !== text) display.textContent = text;
    const toggle = find('[data-pt="timer"]');
    const mode = timer ? (timer.deadline || timer.resumedAt ? 'pause' : 'resume') : 'start';
    if (toggle.dataset.mode !== mode) {
      toggle.dataset.mode = mode;
      toggle.innerHTML = icon(mode === 'pause' ? 'pause' : 'play') + (mode === 'pause' ? 'Pause timer' : mode === 'resume' ? 'Resume timer' : 'Start session');
    }
    find('[data-pt="finish"]').hidden = !timer;
    const edit = find('[data-pt="settings"]');
    edit.hidden = stopwatch;
    edit.disabled = !!timer;
    edit.title = timer ? 'Finish this session to change the duration' : 'Change timer duration';
  }

  function closeSettings(restoreFocus = false) {
    const menu = find('.pt-settings');
    if (!menu || menu.hidden) return;
    menu.hidden = true;
    const toggle = find('[data-pt="settings"]');
    toggle.setAttribute('aria-expanded', 'false');
    if (restoreFocus) toggle.focus();
  }

  function toggleSettings() {
    const form = find('.pt-settings');
    if (!form.hidden) return closeSettings(true);
    form.hidden = false;
    find('[data-pt="settings"]').setAttribute('aria-expanded', 'true');
    const input = find('[name="duration"]');
    input.value = minutes();
    input.focus();
    input.select();
  }

  function submitDuration(event) {
    if (!event.target.matches('.pt-settings')) return;
    event.preventDefault();
    const input = find('[name="duration"]');
    if (!input.reportValidity()) return;
    applySettings({ minutes: clamp(Number(input.value), 1, 240) });
    closeSettings(true);
    updateClock();
  }

  function readMeter(signature) {
    const match = String(signature || '').match(/^\s*(\d+)\s*\/\s*(\d+)\s*$/);
    return match && Number(match[2]) > 0
      ? { beats: clamp(Number(match[1]), 1, 16), unit: Number(match[2]) }
      : { beats: 4, unit: 4 };
  }

  function songTempo() {
    return clamp(Number(song.bpm) || 90, MIN_BPM, MAX_BPM);
  }

  function setTempo(value) {
    if (!Number.isFinite(value)) return;
    bpm = clamp(value, MIN_BPM, MAX_BPM);
    const all = read(SETTINGS_KEY, settings);
    applySettings({ tempos: { ...all.tempos, [song.id]: bpm } });
    showTempo();
  }

  function showTempo() {
    const value = find('.pt-bpm');
    if (!value) return;
    value.value = String(bpm);
    const compact = find('.pt-mini-tempo strong');
    if (compact) {
      compact.textContent = bpm;
      compact.parentElement.setAttribute('aria-label', 'Expand metronome, ' + bpm + ' beats per minute');
    }
    document.dispatchEvent(new Event('practice-tempo'));
    find('[data-pt="reset-tempo"]').disabled = bpm === songTempo();
    for (const root of [container, metroSlot]) {
      root.querySelectorAll('[data-pt="slower"]').forEach(button => button.disabled = bpm <= MIN_BPM);
      root.querySelectorAll('[data-pt="faster"]').forEach(button => button.disabled = bpm >= MAX_BPM);
    }
  }

  function tapTempo() {
    const now = performance.now();
    if (!taps.length || now - taps[taps.length - 1] > 2100) taps = [];
    if (taps.length && now - taps[taps.length - 1] < 130) return;
    taps = [...taps.slice(-5), now];
    if (taps.length > 1) setTempo(60000 * (taps.length - 1) / (now - taps[0]));
    const tap = find('[data-pt="tap"]');
    tap.classList.remove('pt-tapped');
    void tap.offsetWidth;
    tap.classList.add('pt-tapped');
  }

  function markBeat(active) {
    const strip = find('.pt-beats');
    if (!strip) return;
    if (active >= 0) lastClickTime = performance.now();
    const mini = find('.pt-mini');
    if (mini) mini.style.setProperty('--measure-progress', String((active + 1) / meter.beats));
    [...strip.children].forEach((beat, i) => beat.classList.toggle('pt-beat-on', i === active));
  }

  function stopMetronome() {
    playing = false;
    clearInterval(scheduler);
    scheduler = null;
    for (const id of visualTimers) clearTimeout(id);
    visualTimers.clear();
    for (const oscillator of oscillators) {
      try { oscillator.stop(); } catch { /* Already ended. */ }
    }
    oscillators.clear();
    markBeat(-1);
    showMetroButton();
  }

  function showMetroButton() {
    const toggle = find('[data-pt="metronome"]');
    if (!toggle) return;
    toggle.innerHTML = icon(playing ? 'pause' : 'play');
    toggle.setAttribute('aria-pressed', String(playing));
    toggle.setAttribute('aria-label', playing ? 'Stop metronome' : 'Start metronome');
    toggle.title = toggle.getAttribute('aria-label');
    const miniToggle = find('.pt-mini [data-pt="metronome"]');
    if (miniToggle) {
      find('.pt-mini').dataset.playing = String(playing);
      miniToggle.innerHTML=toggle.innerHTML;
      miniToggle.setAttribute('aria-pressed',String(playing));
      miniToggle.setAttribute('aria-label',toggle.title);
    }
  }

  function queueBeat(when, index, compound) {
    const oscillator = audio.createOscillator();
    const gain = audio.createGain();
    const accent = index === 0;
    const pulse = compound && index % 3 === 0;
    oscillator.type = 'sine';
    oscillator.frequency.value = accent ? 1250 : pulse ? 1000 : 760;
    gain.gain.setValueAtTime(0.0001, when);
    gain.gain.exponentialRampToValueAtTime(accent || pulse ? 0.23 : 0.14, when + 0.002);
    gain.gain.exponentialRampToValueAtTime(0.0001, when + 0.045);
    oscillator.connect(gain);
    gain.connect(audio.destination);
    oscillators.add(oscillator);
    oscillator.onended = () => {
      oscillators.delete(oscillator);
      oscillator.disconnect();
      gain.disconnect();
    };
    oscillator.start(when);
    oscillator.stop(when + 0.05);
    const id = setTimeout(() => {
      visualTimers.delete(id);
      if (playing) markBeat(index);
    }, Math.max(0, (when - audio.currentTime) * 1000));
    visualTimers.add(id);
  }

  function scheduleBeats() {
    if (!playing || !audio || audio.state !== 'running') return;
    const now = audio.currentTime;
    const compound = meter.unit === 8 && meter.beats >= 6 && meter.beats % 3 === 0;
    const interval = (60 / bpm) / (compound ? 3 : 1);
    if (nextBeatAt < now - 0.05) nextBeatAt = now + 0.015;
    while (nextBeatAt < now + 0.09) {
      queueBeat(nextBeatAt, beatIndex, compound);
      beatIndex = (beatIndex + 1) % meter.beats;
      nextBeatAt += interval;
    }
  }

  async function toggleMetro() {
    if (playing) return stopMetronome();
    const Context = window.AudioContext || window.webkitAudioContext;
    if (!Context) return callbacks.notify?.('Audio is unavailable in this browser.');
    try {
      audio ||= new Context();
      playing = true;
      showMetroButton();
      if (audio.state !== 'running') await audio.resume();
      if (!playing) return;
      beatIndex = 0;
      nextBeatAt = audio.currentTime + 0.025;
      scheduleBeats();
      clearInterval(scheduler);
      scheduler = setInterval(scheduleBeats, 25);
    } catch {
      stopMetronome();
      callbacks.notify?.('Metronome audio could not start. Check audio access and try again.');
    }
  }

  function handleClick(event) {
    const action = event.target.closest('button[data-pt]')?.dataset.pt;
    switch (action) {
      case 'timer': toggleTimer(); break;
      case 'finish': finishSession(); break;
      case 'settings': toggleSettings(); break;
      case 'metronome': toggleMetro(); break;
      case 'expand':
        if (metroDialog) closeMetro();
        else openMetro(event.target.closest('button'));
        break;
      case 'slower': setTempo(bpm - 1); break;
      case 'faster': setTempo(bpm + 1); break;
      case 'reset-tempo':
        taps = [];
        setTempo(songTempo());
        break;
      case 'tap': tapTempo(); break;
    }
  }

  function handleChange(event) {
    if (!event.target.matches('.pt-bpm')) return;
    if (event.target.value !== '' && Number.isFinite(event.target.valueAsNumber)) {
      setTempo(event.target.valueAsNumber);
    } else {
      showTempo();
    }
  }

  function handleKey(event) {
    if (event.key === 'Escape') closeSettings(true);
    if (event.key === 'Enter' && event.target.matches('.pt-bpm')) event.target.blur();
  }

  function outside(event) {
    if (!event.target.closest('.pt-settings, [data-pt="settings"]')) closeSettings();
  }

  function unmount() {
    smartCleanup?.(); smartCleanup = null;
    window.removeEventListener('scroll',queueMini);
    cancelAnimationFrame(miniFrame); miniFrame = null;
    closeMetro(false);
    window.removeEventListener('resize', positionMini);
    metroSlot.replaceChildren();
    dailyDrill?.destroy(); dailyDrill = null;
    pattern?.destroy(); pattern=null; patternState=null;
    stopMetronome();
    document.removeEventListener('pointerdown', outside);
    if (!container) return;
    container.removeEventListener('click', handleClick);
    container.removeEventListener('change', handleChange);
    container.removeEventListener('keydown', handleKey);
    container.removeEventListener('submit', submitDuration);
    container = null;
  }

  function mount(target, selectedSong, handlers = {}) {
    unmount();
    song = selectedSong;
    callbacks = handlers;
    settings = read(SETTINGS_KEY, settings);
    state = read(TIMER_KEY, state);
    if (!Array.isArray(state.pending)) state.pending = [];
    deliverSessions();
    container = target;
    bpm = clamp(Number(settings.tempos?.[song.id]) || songTempo(), MIN_BPM, MAX_BPM);
    meter = readMeter(song.meter);
    taps = [];
    const timeSignature = meter.beats + '/' + meter.unit;
    target.innerHTML = `
      <div class="pt-wrap">
        ${DailyDrills.isCourse(song.id) && handlers.getSessions ? '<section class="pt-card pt-drill" hidden aria-label="Guitar course"></section>' : ''}
        ${!handlers.stopwatch ? '<details class="pt-smart"><summary><strong>Smart timer on</strong><span data-smart-status></span></summary><div><button type="button" data-smart-mic aria-pressed="false">Listen for guitar</button><button type="button" data-smart-toggle>Turn off</button></div></details>' : ''}
        <section class="pt-card pt-timer" aria-label="Practice timer">
          <header class="pt-header">
            <h2>${icon('timer')}<span class="pt-timer-title">Practice timer</span></h2>
            <button class="pt-icon-btn pt-settings-toggle" type="button" data-pt="settings" aria-label="Change timer duration" aria-expanded="false">${icon('adjust')}</button>
          </header>
          <form class="pt-settings" hidden>
            <label>Session length <span>(minutes)</span><input name="duration" type="number" inputmode="numeric" step="1" min="1" max="240" required></label>
            <button class="pt-apply" type="submit">Set duration</button>
          </form>
          <div class="pt-timer-song"></div>
          <div class="pt-clock" role="timer" aria-label="Time remaining">15:00</div>
          <div class="pt-visual"><canvas aria-hidden="true"></canvas></div>
          <div class="pt-timer-actions">
            <button class="pt-start" type="button" data-pt="timer"></button>
            <button class="pt-finish" type="button" data-pt="finish" aria-label="Finish and save session" title="Finish and save session" hidden>${icon('stop')}Finish</button>
          </div>
        </section>
        <section class="pt-card pt-metronome" aria-label="Metronome">
          <header class="pt-header">
            <h2>${icon('metro')}Metronome</h2>
            <button class="pt-icon-btn pt-metro-toggle" type="button" data-pt="metronome" aria-label="Start metronome"></button>
          </header>
          <div class="pt-tempo-control">
            <button class="pt-step" type="button" data-pt="slower" aria-label="Decrease tempo">${icon('minus')}</button>
            <label class="pt-tempo-value"><input type="number" class="pt-bpm" aria-label="Tempo in beats per minute" min="${MIN_BPM}" max="${MAX_BPM}" inputmode="numeric" step="1"><span>BPM</span></label>
            <button class="pt-step" type="button" data-pt="faster" aria-label="Increase tempo">${icon('plus')}</button>
          </div>
          <div class="pt-beats" aria-hidden="true">${'<i></i>'.repeat(meter.beats)}</div>
          <div class="pt-metro-footer"><span>${timeSignature} time</span><button type="button" data-pt="reset-tempo">Reset to ${songTempo()} BPM</button><button type="button" data-pt="tap">Tap tempo</button><button type="button" data-pt="expand">Expand</button></div>
        </section>
        ${!handlers.stopwatch ? '<div class="pt-mini" role="group" aria-label="Pinned metronome" hidden><button type="button" data-pt="metronome" aria-label="Start metronome"></button><button type="button" data-pt="expand" class="pt-mini-tempo" title="Expand metronome"><small>Metronome</small><strong></strong><span>BPM</span></button><button type="button" data-pt="slower" aria-label="Decrease metronome tempo">'+icon('minus')+'</button><button type="button" data-pt="faster" aria-label="Increase metronome tempo">'+icon('plus')+'</button></div>' : ''}
      </div>`;
    if (!handlers.stopwatch) {
      smartCleanup = window.SmartPractice?.mount(find('.pt-smart'), {
        song, manual: () => !!state.timer, clickTime: () => lastClickTime, save: handlers.onSession, notify: handlers.notify
      });
      positionMini();
      window.addEventListener('scroll',queueMini,{passive:true});
      window.addEventListener('resize',positionMini);
    }
    if (DailyDrills.isCourse(song.id) && handlers.getSessions) {
      dailyDrill = DailyDrills.mount(find('.pt-drill'), {
        song, getSessions: handlers.getSessions, rate: handlers.rateDrill, notify: handlers.notify,
        select: handlers.selectLesson, openTab: handlers.openLesson, finish: () => finishSession(),
        start: level => {
          if (!state.timer && !state.pending.some(s => s.drill && s.seconds >= DailyDrills.seconds)) {
            toggleTimer({level, section: song.sections[song.lastSection || 0].name});
          }
        },
        toggle: () => toggleTimer()
      });
    }
    pattern=FretPattern.mount(find('.pt-visual canvas'),()=>{
      const timer=state.timer;
      const elapsed=timer?.kind==='stopwatch' ? stopwatchElapsed(timer) : timer ? timer.durationMs-remaining(timer) : 0;
      return {seconds:elapsed/1000};
    });
    target.addEventListener('click', handleClick);
    target.addEventListener('change', handleChange);
    target.addEventListener('keydown', handleKey);
    target.addEventListener('submit', submitDuration);
    document.addEventListener('pointerdown', outside);
    showTempo();
    showMetroButton();
    scheduleClock();
  }

  window.addEventListener('storage', event => {
    if (event.key === TIMER_KEY) {
      state = read(TIMER_KEY, { timer: null, pending: [] });
      scheduleClock();
    } else if (event.key === SETTINGS_KEY) {
      settings = read(SETTINGS_KEY, settings);
      if (song) bpm = clamp(Number(settings.tempos?.[song.id]) || songTempo(), MIN_BPM, MAX_BPM);
      showTempo();
      updateClock();
    }
  });
  document.addEventListener('visibilitychange', () => {
    if (document.hidden) stopMetronome();
    else {
      checkTime();
      deliverSessions();
    }
  });
  window.addEventListener('pagehide', stopMetronome);

  window.PracticeTools = { mount, unmount, refresh: updateClock, manualSnapshot };
})();
