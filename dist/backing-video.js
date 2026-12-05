(() => {
  const host = document.getElementById('backing-video');
  const movie = host.querySelector('video');
  const picker = host.querySelector('input[type=file]');
  const tempo = host.querySelector('input[type=number]');
  const controls = host.querySelector('.backing-local');
  const performance = host.querySelector('[data-performance]');
  const embed = host.querySelector('.backing-embed');
  const status = host.querySelector('[role=status]');
  let song, fileURL, tutorialID;

  function clear() {
    movie.pause();
    movie.removeAttribute('src');
    movie.load();
    if (fileURL) URL.revokeObjectURL(fileURL);
    fileURL = null;
    embed.replaceChildren();
    performance.textContent = 'Play tutorial';
    performance.setAttribute('aria-expanded', 'false');
    controls.hidden = true;
    picker.value = '';
    status.textContent = '';
  }

  performance.onclick = () => {
    const wasOpen = embed.childElementCount > 0;
    clear();
    if (wasOpen) return;
    performance.textContent = 'Close tutorial';
    performance.setAttribute('aria-expanded', 'true');
    const frame = document.createElement('iframe');
    frame.src = 'performance-video.html#' + encodeURIComponent(tutorialID);
    frame.title = song.title + ' guitar lesson';
    frame.allow = 'autoplay; encrypted-media; fullscreen; picture-in-picture';
    frame.allowFullscreen = true;
    embed.append(frame);
  };
  picker.onchange = () => {
    const file = picker.files[0];
    if (!file || !song) return;
    clear();
    fileURL = URL.createObjectURL(file);
    movie.src = fileURL;
    controls.hidden = false;
    tempo.value = song.bpm || 90;
    status.textContent = file.name + ' · Original speed ' + (song.bpm || 90) + ' BPM from the song sheet';
  };
  movie.onerror = () => {
    if (fileURL) status.textContent = 'This video could not be played. Try an H.264 MP4.';
  };
  movie.onratechange = () => { if (song && fileURL) tempo.value = Math.round((song.bpm || 90) * movie.playbackRate); };
  tempo.onchange = () => {
    if (!tempo.reportValidity() || !tempo.value) return;
    movie.playbackRate = Number(tempo.value) / (song.bpm || 90);
  };
  host.querySelector('[data-reset]').onclick = () => {
    movie.playbackRate = 1;
    tempo.value = song.bpm || 90;
  };
  host.querySelector('[data-close]').onclick = clear;
  window.BackingVideo = {
    isPlaying() {
      return (!movie.paused && !movie.muted && movie.volume > 0) ||
        embed.querySelector('iframe')?.contentDocument?.documentElement.dataset.playing === 'true';
    },
    mount(selected) {
      if (song?.id === selected?.id) return;
      clear();
      song = selected;
      const source = selected && window.TabReader.tutorialURL(selected);
      tutorialID = source ? new URL(source).searchParams.get('v') :
        ['about-you-the-1975', 'about-you-easy'].includes(selected?.id) ? 'SEWxRS8Hd8k' : null;
      performance.hidden = !tutorialID;
      if (song) {
        tempo.min = Math.ceil((song.bpm || 90) / 4);
        tempo.max = (song.bpm || 90) * 2;
      }
    }
  };
})();
