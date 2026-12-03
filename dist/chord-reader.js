(() => {
  'use strict';

  const chord = /^(?:[A-G](?:#|b|♯|♭)?(?:maj|min|m|M|dim|aug|sus|add|no|alt|[0-9#b♯♭+°()-])*(?:\/[A-G](?:#|b|♯|♭)?)?|N\.C\.)$/;
  const escape = value => String(value).replace(/[&<>"']/g, ch => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'})[ch]);
  const expandTabs = text => {
    let result = '';
    for (const ch of text) result += ch === '\t' ? ' '.repeat(8 - result.length % 8) : ch;
    return result;
  };
  const tabRow = /^\s*(?:[a-g][#b♯♭]?)?\s*\|?[-‒−–|]{2,}|^\s*[a-g][#b♯♭]?\s*\|/i;
  const annotation = /^\s*(?:bars?\s+\d|\d+[.)]\s|(?:capo|tuning|tempo|bpm|time signature)\s*[:=])/i;
  const label = (name, index) => ({name, index});

  // A chord line is only a line of chord tokens, optionally separated by barlines.
  function chordLine(text) {
    const words = [...text.matchAll(/[^\s|]+/g)];
    if (!words.length || !words.every(word => chord.test(word[0]))) return null;
    return words.map(word => label(word[0],word.index));
  }

  function inlineLine(text) {
    const marks = [];
    let lyrics = '', offset = 0;
    for (const match of text.matchAll(/\[([^\[\]]+)\]/g)) {
      if (!chord.test(match[1].trim())) continue;
      lyrics += text.slice(offset,match.index);
      marks.push(label(match[1].trim(),lyrics.length));
      offset = match.index + match[0].length;
    }
    return marks.length ? {marks,lyrics:lyrics + text.slice(offset)} : null;
  }

  // Chords are anchored to a word rather than visual spaces, so wrapping a line
  // on a narrow screen doesn't move a chord to an unrelated lyric.
  function lyricLine(lyrics, marks = []) {
    const words = [...lyrics.matchAll(/\S+/g)].map(word => ({
      text:word[0], start:word.index, marks:[]
    }));
    const trailing = [];
    for (const mark of marks) {
      const word = words.find(word => mark.index < word.start + word.text.length);
      if (word) word.marks.push(mark);
      else trailing.push(mark);
    }
    const chordMarkup = name => '<span class="fr-guide-chord">' + escape(name) + '</span>';
    // Fill the syllable extending from each change to the next change.
    const html = words.map(word => {
      const segments = [];
      let cursor = 0, names = [];
      for (const mark of word.marks) {
        const at = Math.max(0,Math.min(word.text.length,mark.index - word.start));
        if (at > cursor) {segments.push({text:word.text.slice(cursor,at),names}); names = [];}
        names.push(mark.name);
        cursor = at;
      }
      segments.push({text:word.text.slice(cursor),names});
      return '<span class="fr-guide-word">' + segments.map(part =>
        '<span class="fr-guide-part"><span class="fr-guide-chord-row">' +
        part.names.map(chordMarkup).join('') +
        '</span><span class="fr-guide-word-text">' + escape(part.text) + '</span></span>'
      ).join('') + '</span>';
    }).join(' ');
    return '<div class="fr-guide-line' + (marks.length ? ' with-chords' : '') + '">' + html +
      (trailing.length ? ' <span class="fr-guide-word"><span class="fr-guide-part"><span class="fr-guide-chord-row">'+
      trailing.map(mark => chordMarkup(mark.name)).join('')+'</span><span class="fr-guide-word-text">&nbsp;</span></span></span>' : '') + '</div>';
  }

  function progression(marks, source = '') {
    // Preserve explicit measure bars; if no bars are given, don't invent them.
    const items = [...marks.map(mark => ({...mark, isBar:false})),
      ...[...source.matchAll(/\|/g)].map(match => ({index:match.index,isBar:true}))].sort((a,b) => a.index - b.index);
    return '<div class="fr-guide-progression">' + items.map(item => item.isBar ?
      '<span class="fr-guide-divider" aria-hidden="true">|</span>' :
      '<span class="fr-guide-chord">' + escape(item.name) + '</span>').join(' ') + '</div>';
  }

  function parse(text) {
    const lines = String(text || '').replace(/\r\n?/g,'\n').split('\n').map(expandTabs);
    const output = [];
    let hasChords = false, hasLyrics = false, hasTab = false, gap = false;
    const append = html => {
      if (gap && output.length) output.push('<div class="fr-guide-gap" aria-hidden="true"></div>');
      gap = false;
      output.push(html);
    };
    for (let i=0; i<lines.length; i++) {
      const line = lines[i];
      const next = lines[i+1] || '';
      if (!line.trim()) {gap = true; continue;}
      if (tabRow.test(line)) {hasTab = true; continue;}
      const inline = inlineLine(line);
      if (inline) {
        hasChords = true;
        if (inline.lyrics.trim() && !/^\s*[|\s]*$/.test(inline.lyrics)) {
          hasLyrics = true; append(lyricLine(inline.lyrics,inline.marks));
        } else append(progression(inline.marks,inline.lyrics));
        continue;
      }
      const marks = chordLine(line);
      if (marks) {
        hasChords = true;
        const nextIsLyrics = next.trim() && !chordLine(next) && !inlineLine(next) && !tabRow.test(next) && !annotation.test(next);
        if (nextIsLyrics) {
          hasLyrics = true; append(lyricLine(next,marks)); i++;
        } else if (!(hasLyrics && tabRow.test(next))) append(progression(marks,line));
        continue;
      }
      if (annotation.test(line)) {
        append('<p class="fr-guide-annotation">'+escape(line.trim())+'</p>');
      } else {
        append(lyricLine(line));
      }
    }
    return hasChords ? {
      html:'<div class="fr-chord-guide">'+ output.join('') + '</div>',
      hasLyrics, hasTab
    } : null;
  }

  function render(song, sectionIndex) {
    const explicit = TabReader.chordGuide?.(song,sectionIndex);
    const section = song.sections?.[sectionIndex];
    const guide = parse(explicit || section?.text);
    if (guide) guide.independent = !!explicit;
    return guide;
  }

  window.ChordReader = Object.freeze({render,parse});
})();
