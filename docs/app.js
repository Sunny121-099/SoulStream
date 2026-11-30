const MOODS = {
  sunny: {
    emoji: '☀️',
    condition: 'Clear / Sunny',
    mood: 'Sunny & Upbeat',
    temp: '28.5°C',
    genre: 'Upbeat Pop, Indie Dance (116 BPM)',
    track: 'Sunny Horizon',
    artist: 'SoulStream Synth',
    chords: [
      [261.63, 329.63, 392.0],
      [349.23, 440.0, 523.25],
      [392.0, 493.88, 587.33],
      [261.63, 329.63, 523.25],
    ],
    tempoMs: 520,
  },
  rainy: {
    emoji: '🌧️',
    condition: 'Rain / Drizzle',
    mood: 'Rainy Day Acoustic',
    temp: '20.4°C',
    genre: 'Lofi Hip Hop, Acoustic (78 BPM)',
    track: 'Rainy Window',
    artist: 'SoulStream Acoustic',
    chords: [
      [220.0, 261.63, 329.63, 392.0],
      [174.61, 220.0, 261.63, 329.63],
      [196.0, 246.94, 293.66, 349.23],
      [164.81, 196.0, 246.94, 329.63],
    ],
    tempoMs: 760,
  },
  cloudy: {
    emoji: '☁️',
    condition: 'Partly Cloudy',
    mood: 'Chill Vibes',
    temp: '23.0°C',
    genre: 'Indie Folk, Soft Jazz (92 BPM)',
    track: 'Cloud Drift',
    artist: 'SoulStream Chill',
    chords: [
      [293.66, 349.23, 440.0],
      [261.63, 329.63, 392.0],
      [233.08, 293.66, 349.23],
      [220.0, 261.63, 329.63],
    ],
    tempoMs: 650,
  },
  fog: {
    emoji: '🌫️',
    condition: 'Fog / Mist',
    mood: 'Ambient & Lo-Fi',
    temp: '17.8°C',
    genre: 'Ambient Beats, Downtempo (72 BPM)',
    track: 'Lo-Fi Mist',
    artist: 'SoulStream Lo-Fi',
    chords: [
      [196.0, 246.94, 293.66, 349.23],
      [174.61, 220.0, 261.63, 329.63],
      [164.81, 196.0, 246.94, 293.66],
      [146.83, 174.61, 220.0, 261.63],
    ],
    tempoMs: 820,
  },
  thunderstorm: {
    emoji: '⛈️',
    condition: 'Thunderstorm',
    mood: 'Electric Energy',
    temp: '22.0°C',
    genre: 'Synthwave, Dark Electronic (120 BPM)',
    track: 'Electric Storm',
    artist: 'SoulStream Wave',
    chords: [
      [130.81, 196.0, 261.63, 311.13],
      [116.54, 174.61, 233.08, 293.66],
      [103.83, 155.56, 207.65, 261.63],
      [116.54, 174.61, 233.08, 293.66],
    ],
    tempoMs: 500,
  },
  snow: {
    emoji: '❄️',
    condition: 'Snow',
    mood: 'Cozy Warmth',
    temp: '-1.5°C',
    genre: 'Neo-Classical, Warm Keys (68 BPM)',
    track: 'Cozy Ember',
    artist: 'SoulStream Keys',
    chords: [
      [261.63, 329.63, 392.0, 493.88],
      [220.0, 261.63, 329.63, 392.0],
      [174.61, 220.0, 261.63, 329.63],
      [196.0, 246.94, 293.66, 392.0],
    ],
    tempoMs: 880,
  },
};

let activeKey = 'thunderstorm';
let isPlaying = false;
let audioCtx = null;
let synthTimer = null;
let progressTimer = null;
let stepIndex = 0;
let progressPct = 0;

function getTimeContext() {
  const hour = new Date().getHours();
  if (hour >= 5 && hour < 12) return { period: 'Morning', greeting: 'Good Morning' };
  if (hour >= 12 && hour < 17) return { period: 'Afternoon', greeting: 'Good Afternoon' };
  if (hour >= 17 && hour < 21) return { period: 'Evening', greeting: 'Good Evening' };
  return { period: 'Late Night', greeting: 'Late Night Vibes' };
}

function renderMood(key, customCity, customTemp) {
  activeKey = key;
  const data = MOODS[key] || MOODS.thunderstorm;
  const time = getTimeContext();

  document.body.dataset.weather = key;
  document.getElementById('previewGreeting').textContent = time.greeting;
  document.getElementById('previewEmoji').textContent = data.emoji;
  if (customCity) {
    document.getElementById('previewCity').textContent = customCity;
  }
  document.getElementById('previewTemp').textContent = `${customTemp || data.temp} • ${data.condition}`;
  document.getElementById('previewMoodPill').textContent = `Mood: ${time.period} • ${data.mood}`;
  document.getElementById('miniArt').textContent = data.emoji;
  document.getElementById('miniTitle').textContent = data.track;
  document.getElementById('miniArtist').textContent = `${data.artist} • Web Preview`;

  document.querySelectorAll('#moodChips .chip').forEach((btn) => {
    btn.classList.toggle('active', btn.dataset.weather === key);
  });

  renderTrackList();
  if (isPlaying) {
    startSynth();
  }
}

function renderTrackList() {
  const container = document.getElementById('previewTrackList');
  container.innerHTML = '';

  Object.entries(MOODS).slice(0, 4).forEach(([key, item]) => {
    const btn = document.createElement('button');
    btn.type = 'button';
    btn.className = `track-item${key === activeKey ? ' active' : ''}`;
    btn.innerHTML = `
      <span>
        <span class="track-title">${item.emoji} ${item.track}</span>
        <span class="track-artist">${item.artist} • ${item.mood}</span>
      </span>
      <span>${key === activeKey && isPlaying ? '🔊' : '▶'}</span>
    `;
    btn.addEventListener('click', () => {
      renderMood(key);
      if (!isPlaying) {
        togglePlayback();
      }
    });
    container.appendChild(btn);
  });
}

function renderMoodGrid() {
  const grid = document.getElementById('moodGrid');
  grid.innerHTML = '';
  Object.entries(MOODS).forEach(([key, item]) => {
    const card = document.createElement('button');
    card.type = 'button';
    card.className = 'mood-card';
    card.innerHTML = `
      <h3>${item.emoji} ${item.condition}</h3>
      <p><strong>${item.mood}</strong><br>${item.genre}</p>
    `;
    card.addEventListener('click', () => {
      renderMood(key);
      if (!isPlaying) {
        togglePlayback();
      }
      window.scrollTo({ top: 0, behavior: 'smooth' });
    });
    grid.appendChild(card);
  });
}

function playChord(freqs, durationSec) {
  if (!audioCtx) return;
  const now = audioCtx.currentTime;
  const master = audioCtx.createGain();
  master.gain.setValueAtTime(0.001, now);
  master.gain.exponentialRampToValueAtTime(0.12, now + 0.08);
  master.gain.exponentialRampToValueAtTime(0.001, now + durationSec);
  master.connect(audioCtx.destination);

  freqs.forEach((freq) => {
    const osc = audioCtx.createOscillator();
    osc.type = activeKey === 'thunderstorm' ? 'triangle' : 'sine';
    osc.frequency.setValueAtTime(freq, now);
    osc.connect(master);
    osc.start(now);
    osc.stop(now + durationSec);
  });
}

function startSynth() {
  stopSynthTimers();
  const AudioContextClass = window.AudioContext || window.webkitAudioContext;
  if (!AudioContextClass) return;
  if (!audioCtx) {
    audioCtx = new AudioContextClass();
  }
  if (audioCtx.state === 'suspended') {
    audioCtx.resume();
  }

  const mood = MOODS[activeKey] || MOODS.thunderstorm;
  stepIndex = 0;
  playChord(mood.chords[0], mood.tempoMs / 1000);
  synthTimer = setInterval(() => {
    stepIndex = (stepIndex + 1) % mood.chords.length;
    playChord(mood.chords[stepIndex], mood.tempoMs / 1000);
  }, mood.tempoMs);

  progressTimer = setInterval(() => {
    progressPct = (progressPct + 2) % 100;
    document.getElementById('progressFill').style.width = `${progressPct}%`;
  }, 200);
}

function stopSynthTimers() {
  if (synthTimer) clearInterval(synthTimer);
  if (progressTimer) clearInterval(progressTimer);
  synthTimer = null;
  progressTimer = null;
}

function togglePlayback() {
  isPlaying = !isPlaying;
  document.getElementById('playPauseBtn').textContent = isPlaying ? '❚❚' : '▶';
  if (isPlaying) {
    startSynth();
  } else {
    stopSynthTimers();
  }
  renderTrackList();
}

function mapWmoToKey(code) {
  if (code === 0 || code === 1) return 'sunny';
  if (code === 2 || code === 3) return 'cloudy';
  if (code === 45 || code === 48) return 'fog';
  if ([71, 73, 75, 77, 85, 86].includes(code)) return 'snow';
  if ([95, 96, 99].includes(code)) return 'thunderstorm';
  return 'rainy';
}

async function detectLiveWeather() {
  const note = document.getElementById('weatherStatusNote');
  if (!navigator.geolocation) {
    note.textContent = 'Geolocation is unavailable in this browser.';
    return;
  }

  note.textContent = 'Detecting your coordinates and local weather...';
  navigator.geolocation.getCurrentPosition(
    async (pos) => {
      try {
        const { latitude, longitude } = pos.coords;
        const resp = await fetch(
          `https://api.open-meteo.com/v1/forecast?latitude=${latitude}&longitude=${longitude}&current_weather=true`
        );
        const data = await resp.json();
        const cw = data.current_weather;
        if (cw) {
          const key = mapWmoToKey(cw.weathercode);
          renderMood(key, 'Your Location', `${cw.temperature.toFixed(1)}°C`);
          note.textContent = `Live weather matched: ${MOODS[key].condition} (${cw.temperature.toFixed(1)}°C).`;
        }
      } catch (_) {
        note.textContent = 'Could not reach Open-Meteo; showing interactive preview instead.';
      }
    },
    () => {
      note.textContent = 'Location permission declined; pick any weather card manually.';
    }
  );
}

document.getElementById('playPauseBtn').addEventListener('click', togglePlayback);
document.getElementById('liveWeatherBtn').addEventListener('click', detectLiveWeather);
document.querySelectorAll('#moodChips .chip').forEach((btn) => {
  btn.addEventListener('click', () => renderMood(btn.dataset.weather));
});

renderMoodGrid();
renderMood('thunderstorm');
