(() => {
  const probe = document.createElement('video');
  probe.volume = 0.5;
  const supportsVolume = probe.volume === 0.5;
  const audioNodes = new WeakMap();
  const pending = new Set();
  const levels = new WeakMap();
  const connecting = new WeakSet();
  let audio;

  function activateAudio() {
    for (const video of pending) {
      pending.delete(video);
      if (!video.isConnected || connecting.has(video)) continue;
      try {
        audio ??= new (window.AudioContext || window.webkitAudioContext)();
        connecting.add(video);
        audio.resume().then(() => {
          if (!video.isConnected || audioNodes.has(video)) return;
          const source = audio.createMediaElementSource(video);
          const gain = audio.createGain();
          gain.gain.value = levels.get(video);
          pending.delete(video);
          source.connect(gain);
          gain.connect(audio.destination);
          audioNodes.set(video, gain);
          video.addEventListener('emptied', () => {
            if (video.getAttribute('src')) return;
            source.disconnect();
            gain.disconnect();
            audioNodes.delete(video);
          });
        }).catch(() => {}).finally(() => connecting.delete(video));
      } catch (_) {
        // Keep regular playback if this browser cannot run Web Audio.
      }
    }
  }

  document.addEventListener('touchend', activateAudio, {passive: true});
  document.addEventListener('click', activateAudio);

  window.applyVideoVolume = (url, level) => {
    if (supportsVolume) return true;
    const video = Array.from(document.querySelectorAll('video')).find(v => (v.currentSrc || v.src) === url);
    if (!video || !(window.AudioContext || window.webkitAudioContext)) return false;
    const source = new URL(video.currentSrc || video.src, location.href);
    if (source.origin !== location.origin) return false;

    const gain = audioNodes.get(video);
    if (gain) {
      gain.gain.setTargetAtTime(level, audio.currentTime, 0.015);
      return true;
    }
    levels.set(video, level);
    pending.add(video);
    if (navigator.userActivation?.isActive) activateAudio();
    return true;
  };
})();
