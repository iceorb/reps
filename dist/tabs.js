(function () {
  'use strict';

  const stringNames = ['e', 'B', 'G', 'D', 'A', 'E'];
  const sectionTitle = /^(?:intro(?:duction)?|verse|pre[- ]?chorus|chorus|refrain|bridge|interlude|instrumental|turnaround|solo|outro|coda|ending|theme|variation|riff)(?:\s+[A-Za-z0-9]+)?$/i;
  const chord = /^(?:[A-G](?:#|b|♯|♭)?(?:maj|min|m|M|dim|aug|sus|add|no|alt|[0-9#b♯♭+°()-])*(?:\/[A-G](?:#|b|♯|♭)?)?|N\.C\.)$/;
  const escapeHTML = value => String(value).replace(/[&<>"']/g, c => ({
    '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;'
  })[c]);

  // Each pair identifies the guitar string (1 is high e) and fret on one pulse.
  const pattern = {
    Em: [[6, 0], [4, 2], [3, 0], [2, 0], [3, 0], [4, 2]],
    G: [[6, 3], [4, 0], [3, 0], [2, 0], [3, 0], [4, 0]],
    Am: [[5, 0], [4, 2], [3, 2], [2, 1], [3, 2], [4, 2]],
    D: [[4, 0], [3, 2], [2, 3], [1, 2], [2, 3], [3, 2]],
    C: [[5, 3], [4, 2], [3, 0], [2, 1], [3, 0], [4, 2]],
    A7: [[5, 0], [4, 2], [3, 0], [2, 2], [3, 0], [4, 2]]
  };

  function measure(name, notes) {
    return { name, notes: notes || pattern[name] };
  }

  function system(measures) {
    const parts = measures.map(({name, notes}) => {
      const width = notes.length * 3 + 2;
      const lines = stringNames.map(() => Array(width).fill('-'));
      notes.forEach((note, pulse) => {
        if (!note) return;
        const strings = Array.isArray(note[0]) ? note : [note];
        for (const [string, fret] of strings) {
          String(fret).split('').forEach((digit, index) => {
            lines[string - 1][1 + pulse * 3 + index] = digit;
          });
        }
      });
      return {
        label: (' ' + name).padEnd(width + 1, ' '),
        lines: lines.map(line => line.join(''))
      };
    });
    const labels = '  ' + parts.map(part => part.label).join('').trimEnd();
    return [labels, ...stringNames.map((name, i) =>
      name + '|' + parts.map(part => part.lines[i]).join('|') + '|'
    )].join('\n');
  }

  function score(name, bars) {
    const systems = [];
    for (let i = 0; i < bars.length; i += 2) systems.push(system(bars.slice(i, i + 2)));
    return {name, text: systems.join('\n\n')};
  }

  // Four quarter-note picking patterns for the simplified accompaniments.
  const picking = {
    G: [[6,3],[4,0],[3,0],[2,0]], D: [[4,0],[3,2],[2,3],[1,2]],
    Em7: [[6,0],[4,0],[3,0],[2,0]], B7: [[5,2],[4,1],[3,2],[2,0]],
    C: [[5,3],[4,2],[3,0],[2,1]], Cm6: [[5,3],[4,1],[3,2],[2,1]],
    F: [[6,1],[4,3],[3,2],[2,1]], C7: [[5,3],[4,2],[3,3],[2,1]],
    Bb: [[5,1],[4,3],[3,3],[2,3]], Eb: [[5,6],[4,8],[3,8],[2,8]]
  };

  function pickedSection(name, names) {
    return score(name, names.map(chord => measure(chord, picking[chord])));
  }

  function initialSongs() {
    const chords = (...names) => names.map(name => measure(name));
    return [
      {
        id: 'greensleeves', title: 'Greensleeves', artist: 'Traditional',
        tuning: 'Standard', capo: 0, bpm: 78, meter: '6/8', type: 'text',
        sections: [
          score('Intro', chords('Am', 'C', 'G', 'Em')),
          score('Verse', [
            measure('Am', [[3, 2], null, null, [2, 1], null, null]),
            measure('C', [[2, 3], null, [1, 0], [1, 1], null, [1, 0]]),
            measure('G', [[2, 3], null, null, [2, 0], null, null]),
            measure('Em', [[3, 0], null, [3, 2], [2, 0], null, null])
          ]),
          score('Outro', chords('C', 'G', 'Em', 'Am'))
        ]
      },
      {
        id: 'ode-to-joy', title: 'Ode to Joy', artist: 'Ludwig van Beethoven',
        tuning: 'Standard', capo: 0, bpm: 96, meter: '4/4', type: 'text',
        sections: [
          score('Theme', [
            measure('C', [[1, 0], [1, 0], [1, 1], [1, 3]]),
            measure('G', [[1, 3], [1, 1], [1, 0], [2, 3]]),
            measure('C', [[2, 1], [2, 1], [2, 3], [1, 0]]),
            measure('G', [[1, 0], null, [2, 3], [2, 3]])
          ]),
          score('Ending', [
            measure('C', [[1, 0], [1, 0], [1, 1], [1, 3]]),
            measure('G', [[1, 3], [1, 1], [1, 0], [2, 3]]),
            measure('C', [[2, 1], [2, 1], [2, 3], [1, 0]]),
            measure('C', [[2, 3], null, [2, 1], [2, 1]])
          ])
        ]
      },
      {
        id: 'ive-seen-it-olivia-dean', title: 'I’ve Seen It', artist: 'Olivia Dean',
        catalogVersion: 2, tuning: 'Standard', capo: 0, bpm: 76, meter: '4/4', type: 'text',
        notes: 'Simplified picking study. Let each bass note ring while you pick the higher strings. Join the two sections to practice the opening changes.',
        sections: [
          pickedSection('Opening changes', ['G','D','Em7','B7']),
          pickedSection('Turnaround', ['C','Cm6','G','G'])
        ]
      },
      {
        id: 'hey-jude-the-beatles', title: 'Hey Jude', artist: 'The Beatles',
        catalogVersion: 2, tuning: 'Standard', capo: 0, bpm: 72, meter: '4/4', type: 'text',
        notes: 'Simplified accompaniment. Start the verse with a steady quarter-note pulse. Loop the four outro chords and hum the refrain over them.',
        sections: [
          pickedSection('Verse changes', ['F','C','C7','F','Bb','F','C','F']),
          pickedSection('Outro loop', ['F','Eb','Bb','F'])
        ]
      },
      {
        id: 'watchtower-jimi-hendrix', title: 'All Along the Watchtower', artist: 'The Jimi Hendrix Experience',
        catalogVersion: 2, tuning: 'Standard', capo: 4, bpm: 88, meter: '4/4', type: 'text',
        notes: 'Simplified rhythm study. With a capo at fret 4, Am, G and F shapes sound as C♯m, B and A. Count two beats per chord. Loop the bass line before adding the upper notes.',
        sections: [
          score('Bass loop', [
            measure('Am    G', [[5,0],null,[6,3],null]),
            measure('F     G', [[6,1],null,[6,3],null])
          ]),
          score('Rhythm picking', [
            measure('Am    G', [[5,0],[2,1],[6,3],[2,0]]),
            measure('F     G', [[6,1],[3,2],[6,3],[3,0]])
          ])
        ]
      }
    ];
  }

  function chordStroke(name, trebleOnly = false) {
    return Fingerings.frets(name).flatMap((fret, i) =>
      fret < 0 || (trebleOnly && i < 2) ? [] : [[6 - i, fret]]);
  }

  // One or two chord shapes per 4/4 bar; the second change falls on beat three.
  function rhythmBar(first, second) {
    const chord = second || first;
    const label = second ? first.padEnd(6, ' ') + second : first;
    return measure(label, [chordStroke(first), null, chordStroke(chord, !second), null]);
  }

  function arrangementHistory(song, iveSeenItSections, heyJudeSections, oldOlivia) {
    let changes;
    switch (song.id) {
      case 'ive-seen-it-olivia-dean': {
        const turnaround = [rhythmBar('C','Cm6'), rhythmBar('G')];
        changes = {bpm:88, notes:'Count four beats per bar. The opening changes twice per bar, then settles on G. Loop the turnaround to hear the major-to-minor color change.',
          sections:[score('Opening cycle',[rhythmBar('G','D'),rhythmBar('Em7','B7'),...turnaround]), score('Turnaround',turnaround)]};
        break;
      }
      case 'hey-jude-the-beatles':
        changes = {bpm:74, notes:'Use a relaxed four-beat pulse in F. Practice the verse changes first, then loop the four-bar coda. The guitar part supports the vocal melody.',
          sections:[score('Verse chords',['F','C','C7','F','Bb','F','C','F'].map(c=>rhythmBar(c))),
            score('Coda',['F','Eb','Bb','F'].map(c=>rhythmBar(c)))]};
        break;
      case 'watchtower-jimi-hendrix':
        changes = {bpm:113,capo:3, notes:'For the studio recording, put a capo on fret 3 in standard tuning. Am, G and F shapes then sound as Cm, B♭ and A♭. Practice the two-bar rhythm cycle under the lead guitar.',
          sections:[song.sections[0],score('Rhythm chords',[rhythmBar('Am','G'),rhythmBar('F','G')])]};
        break;
      default: return [song];
    }
    const second = {...song, ...changes, arrangementRevision: 2};
    if (song.id === 'hey-jude-the-beatles') return [song, second, {...second, arrangementRevision: 3,
      notes: 'Beginner guitar adaptation in F at 74 BPM. The source PDF is piano notation, not guitar tab; the playable accompaniment uses simplified chords and rhythms. Loop the four-bar outro as desired (18 cycles in the source score).',
      sections: heyJudeSections}];
    if (song.id !== 'ive-seen-it-olivia-dean') return [song, second];

    // Revision 3 shipped on iOS and can arrive in a web backup.
    const turnaround = [rhythmBar('F', 'Fm'), rhythmBar('C')];
    const third = {...second, arrangementRevision: 3, bpm: 91, capo: 4,
      notes: "In the recording's key: capo on fret 4, so C, G, Am7, E, F and Fm sound as E, B, C♯m7, G♯, A and Am. Two chords per bar. F and Fm are barre chords; loop the turnaround until they feel easy.",
      sections: [score('Main cycle', [rhythmBar('C', 'G'), rhythmBar('Am7', 'E'), ...turnaround]), score('Turnaround', turnaround)]};
    const fourth = {...third, arrangementRevision: 4, capo: 0,
      notes: 'Fingerpicked guitar in standard tuning. Let the notes ring. The score starts at 91 BPM and slows to 88 in bar 44 and 70 in bar 45.',
      sections: oldOlivia};
    return [song, second, third, fourth, {...fourth, sections: iveSeenItSections, arrangementRevision: 5}];
  }

  let histories = new Map();
  let oliviaGuide = [];
  let bundledScores = [];
  let ratings = {difficulties: [], playingStyles: [], songs: {}};
  function arrangementRating(song) {
    const suggested = ratings.songs[song.id] || {};
    const difficulty = typeof song.difficulty === 'string' && song.difficulty || suggested.difficulty;
    const playingStyle = typeof song.playingStyle === 'string' && song.playingStyle || suggested.playingStyle;
    return {difficulty, playingStyle, guitarTone: suggested.guitarTone, summary: [difficulty, playingStyle].filter(Boolean).join(' · ')};
  }

  function renderRating(container, song) {
    const {difficulty, playingStyle, summary} = arrangementRating(song);
    container.hidden = !summary;
    container.replaceChildren();
    if (!summary) {
      container.removeAttribute('aria-label');
      return;
    }
    const level = ratings.difficulties.indexOf(difficulty) + 1;
    const steps = ratings.difficulties.length;
    const spoken = [];
    if (difficulty) {
      const meter = level ? '<span class="rating-meter">' + ratings.difficulties.map((_, i) =>
        '<i class="' + (i < level ? 'filled' : '') + '"></i>').join('') + '</span>' : '';
      container.innerHTML = '<span class="rating-level" aria-hidden="true">' + meter +
        '<span>' + escapeHTML(difficulty) + '</span></span>';
      spoken.push((level ? 'Difficulty ' + level + ' of ' + steps : 'Difficulty') + ', ' + difficulty);
    }
    if (playingStyle) {
      const style = document.createElement('span');
      style.className = 'rating-style';
      style.setAttribute('aria-hidden', 'true');
      style.textContent = playingStyle;
      container.append(style);
      spoken.push('Playing style, ' + playingStyle);
    }
    container.setAttribute('role', 'img');
    container.setAttribute('aria-label', spoken.join('. '));
  }
  async function loadSections(resource) {
    const response = await fetch('assets/tabs/' + resource + '.txt');
    if (!response.ok) throw new Error('Could not load the starter tab: ' + resource);
    return parseSections(await response.text());
  }

  const retiredIDs = ['greensleeves', 'ode-to-joy'];
  const retiredOriginals = initialSongs().filter(song => retiredIDs.includes(song.id));
  function isRetiredOriginal(song) {
    const original = retiredOriginals.find(s => s.id === song.id);
    if (!original) return false;
    const ignored = ['libraryOrder', 'lastSection', 'createdAt', 'updatedAt', 'pinned'];
    return Object.keys({...original, ...song}).every(key =>
      ignored.includes(key) || JSON.stringify(original[key] ?? null) === JSON.stringify(song[key] ?? null));
  }

  async function seeds() {
    const [index, catalog] = await Promise.all([
      fetch('assets/tabs/bundled-songs.json'),
      fetch('assets/tabs/arrangement-ratings.json').then(r => r.ok ? r.json() : null).catch(() => null)
    ]);
    if (catalog) ratings = catalog;
    if (!index.ok) throw new Error('Could not load the song catalog.');
    bundledScores = await index.json();
    const [iveSeenItSections, heyJudeSections, guide, oldOlivia] = await Promise.all(
      ['ive-seen-it', 'hey-jude', 'ive-seen-it-chords', 'ive-seen-it-v4'].map(loadSections)
    );
    oliviaGuide = guide;
    histories = new Map(initialSongs().filter(song => !retiredIDs.includes(song.id)).map(song => [song.id, arrangementHistory(song, iveSeenItSections, heyJudeSections, oldOlivia)]));
    const versions = await Promise.all(bundledScores.map(async ({resource, previousResource, previousNotes, previousBPM, hasReferencePDF, tutorialURL, ...song}) => {
      const [sections, prior] = await Promise.all([loadSections(resource), previousResource && loadSections(previousResource)]);
      const latest = {capo: 0, tuning: 'Standard', ...song, type: 'text', meter: '4/4', sections};
      if (!prior) return [latest];
      return [{...latest, bpm: previousBPM ?? latest.bpm, notes: previousNotes ?? latest.notes, sections: prior}, {...latest, arrangementRevision: 2}];
    }));
    for (const history of versions) histories.set(history[0].id, history);
    return Array.from(histories.values(), versions => versions[versions.length - 1]);
  }

  function reviseArrangement(saved) {
    const versions = histories.get(saved.id);
    const revision = Math.max(1, saved.arrangementRevision || 1);
    if (!versions || revision >= versions.length) return saved;
    const result = {...saved};
    for (let i = revision; i < versions.length; i++) {
      for (const key of ['sections','bpm','capo','notes']) {
        if (JSON.stringify(result[key]) === JSON.stringify(versions[i - 1][key])) result[key] = versions[i][key];
      }
      result.arrangementRevision = versions[i].arrangementRevision;
    }
    return result;
  }

  function parseSections(text) {
    const sections = [];
    let name = 'Tab';
    let lines = [];
    let hasTitle = false;
    const store = () => {
      const first = lines.findIndex(line => line.trim());
      let end = lines.length;
      while (end && !lines[end - 1].trim()) end--;
      if (first >= 0 || hasTitle) {
        sections.push({name, text: first < 0 ? '' : lines.slice(first, end).join('\n')});
      }
      lines = [];
    };
    for (const line of String(text || '').replace(/^\uFEFF/, '').replace(/\r\n?/g, '\n').split('\n')) {
      const value = line.trim();
      const bracket = /^\[([^\[\]]{1,100})\]\s*:?$/.exec(value);
      const heading = value.replace(/:$/, '').trim();
      if ((bracket && !chord.test(bracket[1].trim())) || sectionTitle.test(heading)) {
        store();
        name = bracket ? bracket[1].trim() : heading;
        hasTitle = true;
      } else {
        lines.push(line);
      }
    }
    store();
    return sections.length ? sections : [{name: 'Tab', text: ''}];
  }

  function parseRow(line) {
    // Decorations beyond the last bar (such as repeat instructions) stay in raw text.
    const match = /^(\s*)([A-Ga-g][#b♯♭]?)\s*\|([0-9xoXOphbPrRsStTvV~./\\+*()<>\[\]×‒−–| -]+)\|\s*$/.exec(line);
    if (!match || !/[-‒−–xX]/.test(match[3])) return null;
    return {
      name: match[2], body: match[3], offset: line.indexOf('|') + 1,
      bars: Array.from(match[3].matchAll(/\|/g), m => m.index)
    };
  }

  function groupAt(lines, index) {
    if (index + 6 > lines.length) return null;
    const rows = lines.slice(index, index + 6).map(parseRow);
    if (rows.some(row => !row)) return null;
    const first = rows[0];
    if (rows.some(row => row.body.length !== first.body.length ||
        row.bars.join(',') !== first.bars.join(','))) return null;
    return rows;
  }

  function chordLine(line) {
    const words = [...line.matchAll(/\S+/g)];
    return words.length && words.every(word => chord.test(word[0])) ? words : null;
  }

  function renderSystem(rows, labels, source) {
    const {body, offset, bars} = rows[0];
    const width = body.length;
    const pos = index => (Math.max(0, Math.min(index, width)) / width * 100).toFixed(3) + '%';
    const harmonies = labels ? labels.map(label =>
      '<span style="left:' + pos(label.index - offset + 0.5) + '">' + escapeHTML(label[0]) + '</span>'
    ).join('') : '';
    const barlines = [0, ...bars.map(i => i + 0.5), width].map(index =>
      '<i class="fr-tab-bar" style="left:' + pos(index) + '"></i>').join('');
    const voices = rows.map(row => {
      const notes = [...row.body.matchAll(/[xX]|[^xX\s|\-‒−–]+/g)].map(note =>
        '<span class="fr-tab-fret" style="left:' + pos(note.index + 0.5) + '">' +
          escapeHTML(note[0]) + '</span>').join('');
      return '<div class="fr-tab-string"><span class="fr-tab-string-name">' +
        escapeHTML(row.name) + '</span><div class="fr-tab-wire">' + notes + '</div></div>';
    }).join('');
    // Long imported systems retain legible fret spacing and can scroll independently.
    const min = Math.max(0, Math.round(width * 4.5) + 20);
    return '<div class="fr-tab-system"><pre class="fr-tab-accessible">' + escapeHTML(source) +
      '</pre><div class="fr-tab-staff" aria-hidden="true" style="min-width:' + min + 'px">' +
      (harmonies ? '<div class="fr-tab-chords">' + harmonies + '</div>' : '') +
      '<div class="fr-tab-voices"><div class="fr-tab-bars">' + barlines + '</div>' +
      voices + '</div></div></div>';
  }

  function render(song, sectionIndex) {
    const section = song && song.sections && (song.sections[sectionIndex] || song.sections[0]);
    if (!section || !section.text) return '<div class="fr-tab-score"><p class="fr-tab-empty">This section has no notation.</p></div>';
    const lines = String(section.text).replace(/\r\n?/g, '\n').split('\n');
    const output = [];
    let raw = [];
    function flush() {
      if (raw.some(line => line.trim())) {
        output.push('<pre class="fr-tab-original">' + escapeHTML(raw.join('\n').replace(/^\n+|\n+$/g, '')) + '</pre>');
      }
      raw = [];
    }
    for (let index = 0; index < lines.length;) {
      const labels = chordLine(lines[index]);
      const start = index + (labels ? 1 : 0);
      const rows = groupAt(lines, start);
      if (rows) {
        flush();
        output.push(renderSystem(rows, labels, lines.slice(index, start + 6).join('\n')));
        index = start + 6;
      } else {
        raw.push(lines[index++]);
      }
    }
    flush();
    return '<div class="fr-tab-score">' + output.join('') + '</div>';
  }

  function chordGuide(song, index) {
    if (song.id !== 'ive-seen-it-olivia-dean') return null;
    const section = song.sections?.[index];
    const original = histories.get(song.id)?.at(-1)?.sections.find(part => part.name === section?.name);
    return original && original.text === section.text ? oliviaGuide.find(part => part.name === section.name)?.text : null;
  }

  function referencePDF(song) {
    const entry = bundledScores.find(entry => entry.id === song?.id);
    if (entry?.hasReferencePDF === false) return null;
    const resource = song?.id === 'hey-jude-the-beatles' ? 'hey-jude' : entry?.resource;
    return resource ? 'assets/tabs/' + resource + '.pdf' : null;
  }

  function tutorialURL(song) {
    return bundledScores.find(entry => entry.id === song?.id)?.tutorialURL ?? null;
  }

  window.TabReader = Object.freeze({seeds, retiredIDs, isRetiredOriginal, reviseArrangement, parseSections, render, referencePDF, tutorialURL, chordGuide,
    arrangementRating, renderRating, get ratings() { return ratings; }});
})();
