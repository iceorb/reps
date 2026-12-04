(() => {
  'use strict';

  const open = [64, 59, 55, 50, 45, 40];
  const pickVariation = [0, -.035, .018, -.012, .035, -.022];
  let nylonRequest;

  async function fetchAsset(file) {
    const response = await fetch('assets/' + file);
    if (!response.ok) throw new Error('Could not load ' + file);
    return response;
  }

  function nylonBank(context) {
    nylonRequest ??= (async () => {
      const library = await (await fetchAsset('guitar-library.json')).json();
      if (library.version !== 1 || !library.banks?.fingerstyle || !Array.isArray(library.samples)) {
        throw new Error('Unsupported nylon guitar library');
      }
      const bytes = await (await fetchAsset(library.banks.fingerstyle)).arrayBuffer();
      const Offline = window.OfflineAudioContext || window.webkitOfflineAudioContext;
      const decoder = Offline ? new Offline(1, 1, 32000) : context;
      const buffer = await decoder.decodeAudioData(bytes);
      const rows = library.samples.filter(s => s.bank === 'fingerstyle' && s.start >= 0 &&
        s.duration > 0 && s.start + s.duration <= buffer.duration + .01);
      if (!['sustain','mute'].every(kind => rows.some(s => s.articulation === kind))) throw new Error('Empty nylon guitar bank');
      return {buffer, rows, positions:new Map()};
    })().catch(error => {
      nylonRequest = undefined;
      throw error;
    });
    return nylonRequest;
  }

  // Nylon notes at the same pitch can sound different on neighboring strings.
  function takesAt(bank, string, pitch, articulation) {
    const key = string + ':' + pitch + ':' + articulation;
    if (bank.positions.has(key)) return bank.positions.get(key);
    const all = bank.rows.filter(s => s.articulation === articulation);
    const onString = all.filter(s => s.string === string &&
      (articulation === 'mute' || Math.abs(s.root - pitch) <= 5));
    const candidates = onString.length ? onString : all;
    const closest = candidates.reduce((best, sample) =>
      Math.abs(sample.root - pitch) < Math.abs(best.root - pitch) ? sample : best);
    const takes = candidates.filter(s => s.root === closest.root && s.string === closest.string)
      .sort((a, b) => a.take - b.take);
    bank.positions.set(key, takes);
    return takes;
  }

  // Twelve recordings from E2, spaced by minor thirds in four-second slots.
  let bankPromise;
  function acousticBank(ctx) {
    if (!bankPromise) {
      bankPromise = fetchAsset('acoustic-guitar.mp3')
        .then(response => response.arrayBuffer())
        .then(bytes => ctx.decodeAudioData(bytes))
        .catch(error => { bankPromise = null; throw error; });
    }
    return bankPromise;
  }

  function release(voice, when, decay = .012) {
    voice.gain.gain.setTargetAtTime(.00001, when, decay);
    voice.source.stop(when + decay * 7);
  }

  let driveCurve;
  function toneNodes(ctx, tone, when) {
    if (tone === 'Acoustic') return [];
    const nodes = [];
    const lead = tone === 'Electric lead';
    if (lead) {
      // The preamp adds harmonics before the guitar speaker rolls off high frequencies.
      if (!driveCurve) {
        driveCurve = Float32Array.from({length: 4097}, (_, i) => .33 * Math.tanh(6 * (2 * i / 4096 - 1)));
      }
      const drive = ctx.createWaveShaper();
      drive.curve = driveCurve;
      nodes.push(drive);
    }
    const cutoff = lead ? 2700 : 3400;
    const pole = Math.exp(-2 * Math.PI * cutoff / ctx.sampleRate);
    nodes.push(ctx.createIIRFilter([1 - pole], [1, -pole]));
    if (!lead) {
      const attack = ctx.createGain();
      attack.gain.setValueAtTime(0, when);
      attack.gain.linearRampToValueAtTime(1, when + .008);
      nodes.push(attack);
    }
    return nodes;
  }

  function mutedStrike(ctx) {
    const buffer = ctx.createBuffer(1, 1920, 32000);
    const samples = buffer.getChannelData(0);
    let seed = 7, noise = 0;
    for (let i = 0; i < samples.length; i++) {
      const t = i / buffer.sampleRate;
      seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0;
      noise += .45 * (seed / 2147483648 - 1 - noise);
      const scrape = noise * Math.exp(-130 * t);
      const knock = .27 * Math.sin(2 * Math.PI * 185 * t) * Math.exp(-105 * t);
      samples[i] = Math.min(1, t / .001) * (scrape + knock);
    }
    return buffer;
  }

  function classicPluck(player, note, when, level) {
    const ctx = player.context;
    const previous = player.strings[note.string];
    if (previous) player.release(previous, when, .009);
    const gain = ctx.createGain();
    gain.gain.value = level * .60;
    const nodes = toneNodes(ctx, player.tone, when);
    const source = ctx.createBufferSource();
    if (note.pitch === null) {
      source.buffer = player.mutedStrike ??= mutedStrike(ctx);
      source.playbackRate.value = 1 + .04 * (5 - note.string);
      source.start(when);
    } else {
      const slot = Math.min(11, Math.max(0, Math.round((note.pitch - 40) / 3)));
      source.buffer = player.bank;
      source.playbackRate.value = 2 ** ((note.pitch - 40 - slot * 3) / 12);
      const skip = player.tone === 'Acoustic' ? 0 : .015;
      source.start(when, slot * 4 + skip, 3.95 - skip);
    }
    let previousNode = source;
    for (const node of nodes) {
      previousNode.connect(node);
      previousNode = node;
    }
    previousNode.connect(gain);
    gain.connect(player.output);
    const voice = {source, gain, classic:true};
    player.strings[note.string] = voice;
    player.voices.add(voice);
    source.onended = () => {
      player.voices.delete(voice);
      if (player.strings[note.string] === voice) delete player.strings[note.string];
      source.disconnect();
      for (const node of nodes) node.disconnect();
      gain.disconnect();
    };
  }

  class GuitarSampler {
    constructor(context, output) {
      this.context = context;
      this.output = output;
      this.strings = [];
      this.voices = new Set();
      this.attacks = Array(6).fill(0);
      this.takes = new Map();
      this.request = 0;
    }

    async setTone(tone) {
      const request = ++this.request;
      let bank, fallback = false;
      if (tone === 'Fingerstyle') {
        try {
          bank = await nylonBank(this.context);
        } catch {
          bank = await acousticBank(this.context);
          fallback = true;
        }
      } else {
        bank = await acousticBank(this.context);
      }
      if (request !== this.request) return false;
      this.tone = tone;
      this.bank = bank;
      this.takes.clear();
      return fallback;
    }

    release(voice, time, seconds) {
      if (!voice) return;
      if (voice.classic) {
        release(voice, time, seconds);
        return;
      }
      if (time >= voice.releaseAt) return;
      voice.releaseAt = time;
      const envelope = voice.gain.gain;
      envelope.cancelScheduledValues(time);
      envelope.setTargetAtTime(0, time, seconds);
      voice.source.stop(time + 7*seconds);
    }

    releaseAll(time, seconds = .012) {
      for (const voice of this.voices) this.release(voice,time,seconds);
      this.voices.clear();
      this.strings = [];
    }

    dispose() {
      this.request++;
      this.releaseAll(this.context.currentTime,.008);
      this.bank = null;
    }

    strike(event, when, beatsPerBar = 4, dampingTime = when) {
      if (!this.bank?.rows) {
        if (event.notes.length >= 3) {
          const struck = new Set(event.notes.map(note => note.string));
          this.strings.forEach((voice, string) => {
            if (!struck.has(string)) {
              this.release(voice, dampingTime, .012);
              delete this.strings[string];
            }
          });
        }
        const level = (event.at % 1 === 0 ? 1 : .87) / Math.sqrt(event.notes.length);
        const spacing = this.tone === 'Fingerstyle' ? .0015 : .008;
        [...event.notes].reverse().forEach((note, i) => classicPluck(this, note, when + i * spacing, level));
        return;
      }
      const phase = event.at % 1, pulse = phase * beatsPerBar;
      const downbeat = phase < .001, onBeat = Math.abs(pulse-Math.round(pulse)) < .001;
      const accent = downbeat ? .80 : onBeat ? .72 : .62;
      const notes = [...event.notes].sort((a,b) => b.string-a.string);
      const treble = Math.min(...notes.map(n => n.string));
      if (notes.length >= 3) {
        const struck = new Set(notes.map(n => n.string));
        this.strings.forEach((voice,string) => {
          if (!struck.has(string)) this.release(voice,when,.013);
        });
      }
      const level = (downbeat ? 1 : onBeat ? .95 : .90) / Math.sqrt(notes.length);
      notes.forEach((note, i) => {
        const count = this.attacks[note.string]++;
        const top = notes.length > 1 && note.string === treble;
        const support = notes.length > 1 && note.string >= 3;
        const velocity = accent - .08 +
          pickVariation[count % pickVariation.length] + (top ? .06 : support ? -.08 : 0);
        this.pluck(note, when + i*.0015, level * (top ? 1.06 : support ? .90 : 1), velocity);
      });
    }

    pluck(note, when, level, velocity) {
      const ctx = this.context, string = note.string, muted = note.pitch === null;
      this.release(this.strings[string],when,muted ? .005 : .009);
      const source = ctx.createBufferSource(), gain = ctx.createGain();
      const pitch = muted ? open[string] : note.pitch;
      const takes = takesAt(this.bank, string, pitch, muted ? 'mute' : 'sustain');
      const index = this.takes.get(takes) || 0;
      const sample = takes[index % takes.length];
      this.takes.set(takes,index+1);
      source.buffer = this.bank.buffer;
      const start = sample.start;
      let length = sample.duration;
      const sourcePitch = muted ? pitch : sample.root;
      const ratio = 2 ** ((pitch-sourcePitch)/12);
      source.playbackRate.value = ratio;
      const strength = .91 + (velocity-.65)*.50;
      gain.gain.value = .65 * level * strength;
      const colour = ctx.createBiquadFilter();
      colour.type = 'highshelf';
      colour.frequency.value = 3100;
      colour.gain.value = (velocity - .72) * 3.5;
      let palm;
      if (note.palmMuted && !muted) {
        // Keep the picked front of the note. Contact with the heel of the hand
        // then damps both the overtones and the vibrating string.
        colour.type = 'lowpass';
        colour.Q.value = .64;
        colour.frequency.setValueAtTime(4000,when);
        colour.frequency.exponentialRampToValueAtTime(1400,when+.035);
        palm = ctx.createGain();
        palm.gain.setValueAtTime(1,when);
        palm.gain.setTargetAtTime(0,when+.012,.070);
        colour.connect(palm); palm.connect(gain);
        length = Math.min(length,.45*ratio);
      } else {
        colour.connect(gain);
      }
      source.connect(colour);
      gain.connect(this.output);
      const voice = {source,gain,releaseAt:Infinity};
      this.strings[string] = voice; this.voices.add(voice);
      source.onended = () => {
        this.voices.delete(voice);
        if (this.strings[string] === voice) delete this.strings[string];
        source.disconnect(); colour.disconnect(); palm?.disconnect(); gain.disconnect();
      };
      source.start(when,start,length);
    }
  }
  window.RepsGuitarSampler = GuitarSampler;
})();
