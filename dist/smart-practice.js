// Automatic time is written in the same format as manual practice. A quiet gap is
// provisional until the next real practice signal, so walking away ends at the last note.
(() => {
  'use strict';
  const grace = 90000, unattended = 600000;
  const pendingKey = 'reps.smart-practice.pending.v1';
  const enabledKey = 'reps.smart-practice.enabled';
  let saving = false, writer;
  let history = [], activeRow, mode = 'Ready';
  let lastDay, savedRows;
  const display = document.getElementById('practice-indicator');
  const stateLabel = display.querySelector('.practice-indicator-state span'), clock = display.querySelector('time');
  function isEnabled() {
    try { return localStorage.getItem(enabledKey) !== 'off'; } catch { return true; }
  }
  // Persisted checkpoints, the in-flight write and the live row describe the same
  // seconds. Count each session ID once, including when the reader is unmounted.
  function drawIndicator() {
    const now = new Date(), day = now.toDateString();
    if (lastDay !== day || !savedRows) {
      lastDay = day;
      savedRows = new Map(history.filter(row => new Date(row.endedAt).toDateString() === day).map(row => [row.id, row.seconds]));
    }
    const manual = window.PracticeTools?.manualSnapshot(now.getTime());
    const rows = new Map(savedRows);
    const append = row => {
      if (row && new Date(row.endedAt).toDateString() === day) rows.set(row.id, row.seconds);
    };
    Object.values(loadPending()).forEach(append);
    manual?.pending.forEach(append);
    append(activeRow);
    append(manual?.row);
    const elapsed = [...rows.values()].reduce((sum,value) => sum + value, 0);
    const text = Math.floor(elapsed/60) + ':' + String(elapsed%60).padStart(2,'0');
    const state = manual?.row ? (manual.running ? 'Manual' : 'Paused') : isEnabled() ? mode : 'Off';
    if (stateLabel.textContent !== state) stateLabel.textContent = state;
    if (clock.textContent !== text) clock.textContent = text;
    display.dataset.state = state;
  }
  function setSessions(rows) { history = rows; savedRows = null; drawIndicator(); }
  function placeIndicator(before) {
    if (before) before.before(display);
    else document.querySelector('.deck-tools').append(display);
  }
  // Off the practice page this only reads credited time. Browsing never starts a session.
  setInterval(() => { if (!document.hidden) drawIndicator(); }, 1000);
  function loadPending() {
    try { return JSON.parse(localStorage.getItem(pendingKey)) || {}; } catch { return {}; }
  }
  function queue(row) {
    const pending = loadPending();
    pending[row.id] = row;
    try { localStorage.setItem(pendingKey, JSON.stringify(pending)); } catch { /* Commit immediately below. */ }
    return row;
  }
  async function flush(rows = []) {
    if (saving || !writer) return;
    saving = true;
    try {
      const batch = {...loadPending(), ...Object.fromEntries(rows.map(row => [row.id, row]))};
      for (const row of Object.values(batch)) {
        await writer(row);
        const pending = loadPending();
        if (pending[row.id]?.seconds === row.seconds && pending[row.id]?.endedAt === row.endedAt) {
          delete pending[row.id];
          localStorage.setItem(pendingKey, JSON.stringify(pending));
        }
      }
    } catch { /* The pending checkpoint is retried on the next tick or visit. */ }
    finally { saving = false; }
  }

  // Reject isolated clicks and unpitched noise. Test successive windows for a
  // periodic signal in the guitar range. Only the input samples in this window are retained.
  function pitched(samples, rate) {
    const stride = Math.max(1, Math.round(rate / 11025));
    const length = Math.floor(samples.length / stride), sr = rate / stride;
    let energy = 0;
    for (let i=0; i<length; i++) energy += samples[i*stride] ** 2;
    if (energy / length < 0.000025) return false;
    let reachedTrough = false;
    const end = Math.min(Math.floor(length / 2), Math.ceil(sr / 62));
    for (let lag=Math.floor(sr/900); lag<=end; lag++) {
      let cross = 0, power = 0;
      for (let i=lag; i<length; i++) {
        const a = samples[i*stride], b = samples[(i-lag)*stride];
        cross += a*b; power += a*a+b*b;
      }
      const correlation = power ? 2*cross/power : 0;
      if (correlation < 0.3) reachedTrough = true;
      if (reachedTrough && correlation > 0.86) return true;
    }
    return false;
  }

  function mount(root, {song, manual, clickTime, save, notify}) {
    writer = save;
    flush();
    let enabled = isEnabled();
    let mic, context, analyser, samples, pendingMic = 0, goodFrames = 0, destroyed = false;
    let lastTick = Date.now(), lastEvidence = 0, startedLoop = 0, wasActive = false, nextWrite = 0;
    let sessionID = null, currentDay = '', millis = 0, row, dirty = false, suspended = false;
    const status = root.querySelector('[data-smart-status]'), micButton = root.querySelector('[data-smart-mic]');
    const toggle = root.querySelector('[data-smart-toggle]');
    function message(value, state) {
      if (status.textContent !== value) status.textContent = value;
      const changed = mode !== state || activeRow?.id !== row?.id || activeRow?.seconds !== row?.seconds;
      mode = state;
      activeRow = row && {id:row.id, seconds:row.seconds, endedAt:row.endedAt};
      if (changed) drawIndicator();
    }
    function saveRow() {
      if (!row || !dirty || !row.seconds) return;
      queue({...row}); dirty = false; flush([row]);
    }
    function end() { saveRow(); sessionID=null; row=null; lastEvidence=0; startedLoop=0; wasActive=false; }
    function add(from,to) {
      if (to <= from) return;
      sessionID ??= globalThis.crypto?.randomUUID?.() || 'smart-'+Date.now()+'-'+Math.random().toString(36).slice(2);
      while (from < to) {
        const d = new Date(from), day = d.toLocaleDateString('en-CA');
        const midnight = new Date(d.getFullYear(),d.getMonth(),d.getDate()+1).getTime();
        const bound = Math.min(to,midnight);
        if (!row || currentDay !== day) {
          saveRow(); currentDay = day; millis = 0;
          row = {id:sessionID+'-'+day, songId:song.id, songTitle:song.title, source:'smart', startedAt:d.toISOString(), seconds:0};
        }
        millis+=bound-from; row.seconds=Math.floor(millis/1000);
        row.endedAt=new Date(bound===midnight?bound-1:bound).toISOString(); dirty=true; from=bound;
      }
    }
    function stopMic() {
      pendingMic++; mic?.getTracks().forEach(track=>track.stop()); mic=null;
      context?.close().catch(()=>{}); context=null; analyser=null; goodFrames=0;
      micButton.setAttribute('aria-pressed','false'); micButton.textContent='Listen for guitar';
    }
    function tick() {
      const now = Date.now(), prev = lastTick; lastTick = now;
      if (!enabled || document.hidden || suspended || manual() || now-prev>5000 || now<prev) {
        end(); message(!enabled?'Off':manual()?'Manual timer':'Paused', suspended?'Ready':'Paused');return;
      }
      const local = window.TabPlayback?.isPlaying() ?? false;
      if (local && window.TabPlayback.isLooping()) startedLoop ||= now;
      else startedLoop=0;
      if (!local && window.BackingVideo?.isPlaying()) {
        end(); goodFrames=0; message('Paused · backing audio','Paused'); return;
      }
      let guitar=false;
      if (analyser && context?.state==='running' && !local) {
        // Browser media can sound through the device's speakers. Exclude its output.
        const mediaPlaying = Array.from(document.querySelectorAll('audio,video')).some(el=>!el.paused&&!el.muted&&el.volume>0);
        if (!mediaPlaying && performance.now()-clickTime()>105) {
          analyser.getFloatTimeDomainData(samples);
          goodFrames=pitched(samples,context.sampleRate)?goodFrames+1:0;
          guitar=goodFrames>=2;
        } else goodFrames=0;
      }
      const capped=startedLoop>0 && now-startedLoop>=unattended;
      const active=(local&&!capped)||guitar;
      if (active) {
        const from = lastEvidence && now-lastEvidence<=grace ? lastEvidence : now;
        add(from,now);lastEvidence=now;
      } else if (capped || (lastEvidence && now-lastEvidence>grace)) {
        saveRow();lastEvidence=0;sessionID=null;row=null;
      }
      if (wasActive&&!active)saveRow();
      wasActive=active;
      const shown=row?.seconds || 0;
      message(active?'Counting · '+Math.floor(shown/60)+':'+String(shown%60).padStart(2,'0'):capped?'Paused · loop unattended':lastEvidence?'Holding your place':mic?'Listening for guitar':'Ready for tab audio',
        active?'Counting':capped?'Paused':lastEvidence?'Holding':mic?'Listening':'Ready');
      if(now>=nextWrite){ saveRow();flush();nextWrite=now+10000; }
    }
    function changeEnabled() {
      tick();enabled=!enabled;
      try {localStorage.setItem(enabledKey,enabled?'on':'off');} catch {}
      if(!enabled){stopMic();end()}
      toggle.textContent=enabled?'Turn off':'Turn on';root.querySelector('strong').textContent='Smart timer '+(enabled?'on':'off');tick();
    }
    async function microphone() {
      if(mic||micButton.getAttribute('aria-busy')==='true'){stopMic();micButton.removeAttribute('aria-busy');return;}
      if(!enabled)changeEnabled();
      const request=++pendingMic;micButton.setAttribute('aria-busy','true');
      try {
        const AC=window.AudioContext||window.webkitAudioContext;
        if(!AC||!navigator.mediaDevices?.getUserMedia)throw Error();
        context=new AC();await context.resume();
        const stream=await navigator.mediaDevices.getUserMedia({audio:{echoCancellation:true,noiseSuppression:false}});
        if(destroyed||request!==pendingMic||document.hidden){stream.getTracks().forEach(t=>t.stop());return;}
        mic=stream;analyser=context.createAnalyser();analyser.fftSize=2048;samples=new Float32Array(analyser.fftSize);
        context.createMediaStreamSource(mic).connect(analyser);
        micButton.setAttribute('aria-pressed','true');micButton.textContent='Stop microphone';tick();
      } catch {if(request===pendingMic){stopMic();notify?.('Microphone unavailable. Tab playback and the manual timer are available.');}}
      finally {if(request===pendingMic||!mic)micButton.removeAttribute('aria-busy');}
    }
    function visibility(){if(document.hidden){stopMic();end()}tick()}
    function interact(){if(startedLoop)startedLoop=Date.now();}
    toggle.textContent=enabled?'Turn off':'Turn on';root.querySelector('strong').textContent='Smart timer '+(enabled?'on':'off');
    toggle.onclick=changeEnabled;micButton.onclick=microphone;
    document.addEventListener('visibilitychange',visibility);
    document.addEventListener('pointerdown',interact,{passive:true});document.addEventListener('keydown',interact);
    const timer=setInterval(tick,250);tick();
    function close(){suspended=true;tick();stopMic();saveRow()}
    window.addEventListener('pagehide',close);
    function restore(){suspended=false;lastTick=Date.now()}
    window.addEventListener('pageshow',restore);
    return ()=>{destroyed=true;close();clearInterval(timer);document.removeEventListener('visibilitychange',visibility);document.removeEventListener('pointerdown',interact);document.removeEventListener('keydown',interact);window.removeEventListener('pagehide',close);window.removeEventListener('pageshow',restore)};
  }
  window.SmartPractice = {mount, setSessions, placeIndicator};
})();
