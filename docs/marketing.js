(() => {
  'use strict';
  const scene = document.getElementById('landscape');
  const label = document.getElementById('scene-label');
  const status = document.getElementById('scene-status');
  const controls = [...document.querySelectorAll('button[data-scene]')];
  const choices = Object.freeze({
    sunset: { label: 'Golden Hour', summary: 'Golden hour · Warm, mellow mood' },
    rain: { label: 'Rainy Day', summary: 'Rainy day · Acoustic, soft and relaxed' },
    night: { label: 'Late Night', summary: 'Late night · Calm, reflective mood' }
  });
  if (!scene || !label || !status) return;
  for (const button of controls) button.addEventListener('click', () => {
    const key = button.dataset.scene;
    if (!Object.prototype.hasOwnProperty.call(choices, key)) return;
    scene.classList.remove('sunset','rain','night');
    scene.classList.add(key);
    label.textContent = choices[key].label;
    status.textContent = choices[key].summary;
    controls.forEach(control => control.setAttribute('aria-pressed', String(control === button)));
  });
})();
