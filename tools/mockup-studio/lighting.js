import * as THREE from 'three';
import { RectAreaLightUniformsLib } from 'three/addons/lights/RectAreaLightUniformsLib.js';

// Each light is a softbox. Angles describe its position around the phone,
// independently of camera framing; size controls the reflected highlight width.
const presets = {
  studio: { label: 'Soft studio', description: 'Broad neutral highlights with gentle fill.', environment: 1, ambient: .5, lights: [[5, '#ffffff', -35, 35, 7], [2, '#e9f0ff', 45, 10, 6], [7, '#ffffff', 150, 25, 4]] },
  dramatic: { label: 'Dramatic side light', description: 'A narrow side highlight with deep contrast.', environment: .12, ambient: .08, lights: [[12, '#ffffff', -75, 15, 3], [.4, '#c6d8ff', 35, 5, 5], [9, '#d9e5ff', 145, 20, 2]] },
  warm: { label: 'Warm sunset', description: 'Warm key light and a cooler edge.', environment: .35, ambient: .2, lights: [[10, '#ffbd7c', -50, 15, 6], [2, '#ffe8c9', 30, 10, 7], [10, '#97c4ff', 140, 25, 3]] },
  cool: { label: 'Cool editorial', description: 'Clean blue tones and a broad white rim.', environment: .5, ambient: .25, lights: [[9, '#bbdfff', -35, 45, 8], [3, '#d8eaff', 55, 0, 5], [12, '#ffffff', 155, 30, 4]] },
  neon: { label: 'Neon cyan / magenta', description: 'Colored softboxes for vivid metallic edges.', environment: .08, ambient: .05, lights: [[18, '#39dfff', -60, 10, 5], [12, '#fb51db', 60, 5, 5], [20, '#9368ff', 170, 35, 3]] },
  rim: { label: 'Rim silhouette', description: 'Strong back edges with minimal front fill.', environment: .05, ambient: .02, lights: [[1, '#ffffff', -20, 20, 5], [12, '#d4e5ff', -140, 10, 3], [16, '#ffffff', 140, 15, 3]] },
  overhead: { label: 'Overhead softbox', description: 'A large top light with soft front fill.', environment: .4, ambient: .15, lights: [[14, '#ffffff', 0, 80, 10], [2, '#ffffff', 0, 0, 8], [6, '#e2eaff', 160, 45, 5]] },
};
const roles = ['key', 'fill', 'rim'];
const $ = id => document.getElementById(id);

export function createLightingRig(scene) {
  RectAreaLightUniformsLib.init();
  const lights = roles.map(() => new THREE.RectAreaLight());
  lights.forEach(light => scene.add(light));
  const ambient = new THREE.HemisphereLight('#ffffff', '#9c9caa', .5);
  scene.add(ambient);
  const ids = ['lighting-preset'];
  function number(id, label, value, min, max, step = '.1') {
    ids.push(id);
    return `<label class="number-field"><span class="field-name">${label}</span><input id="${id}" aria-label="${label}" type="number" value="${value}" min="${min}" max="${max}" step="${step}" data-scrub="${step}"/></label>`;
  }
  const globalFields = number('rig-angle', 'Rig rotation', 0, -3600, 3600, '1') + number('environment-light', 'Reflections', 1, 0, 50) + number('ambient-light', 'Ambient fill', .5, 0, 50);
  $('lighting-controls').innerHTML = `<label>Lighting setup<select id="lighting-preset" aria-label="Lighting setup">${Object.entries(presets).map(([id, preset]) => `<option value="${id}">${preset.label}</option>`).join('')}<option value="custom">Custom</option></select></label><p id="lighting-description" class="field-help"></p><div class="number-stack">${globalFields}</div><div class="panel-title"><span>Light sources</span><button id="reset-lighting" class="text-button" type="button">Reset lights</button></div>` + roles.map((role, index) => {
    ids.push(`${role}-enabled`, `${role}-color`);
    return `<details class="light-source" ${index === 0 ? 'open' : ''}><summary>${role[0].toUpperCase() + role.slice(1)} softbox</summary><label class="check"><span>Enabled</span><input id="${role}-enabled" aria-label="${role} light enabled" type="checkbox" checked/></label><label>Color<input id="${role}-color" aria-label="${role} light color" type="color" value="#ffffff"/></label><div class="number-stack">${number(`${role}-power`, `${role} intensity`, 5, 0, 100)}${number(`${role}-azimuth`, `${role} azimuth`, 0, -3600, 3600, '1')}${number(`${role}-elevation`, `${role} elevation`, 20, -90, 90, '1')}${number(`${role}-size`, `${role} size`, 5, .1, 50)}${number(`${role}-distance`, `${role} distance`, 10, .1, 1000)}</div></details>`;
  }).join('');
  function describe() {
    $('lighting-description').textContent = presets[$('lighting-preset').value]?.description || 'Your custom light rig.';
  }
  function apply(name) {
    const preset = presets[name];
    if (!preset) return;
    const values = { 'lighting-preset': name, 'rig-angle': 0, 'environment-light': preset.environment, 'ambient-light': preset.ambient };
    roles.forEach((role, i) => {
      const [power, color, azimuth, elevation, size] = preset.lights[i];
      Object.assign(values, { [`${role}-enabled`]: true, [`${role}-power`]: power, [`${role}-color`]: color, [`${role}-azimuth`]: azimuth, [`${role}-elevation`]: elevation, [`${role}-size`]: size, [`${role}-distance`]: 10 });
    });
    for (const [id, value] of Object.entries(values)) {
      if ($(id).type === 'checkbox') $(id).checked = value;
      else { $(id).value = value; $(id).dataset.lastValid = String(value); }
    }
    describe();
    $('lighting-preset').dispatchEvent(new Event('input', { bubbles: true }));
  }
  $('lighting-preset').addEventListener('change', () => { apply($('lighting-preset').value); describe(); });
  $('reset-lighting').onclick = () => apply('studio');
  $('lighting-controls').addEventListener('input', e => {
    if (e.target.id !== 'lighting-preset') { $('lighting-preset').value = 'custom'; describe(); }
  });
  apply('studio');
  return {
    ids: [...new Set(ids)], apply, describe,
    update(numeric) {
      const master = numeric('light');
      scene.environmentIntensity = numeric('environment-light') * master;
      ambient.intensity = numeric('ambient-light') * master;
      roles.forEach((role, i) => {
        const light = lights[i];
        const azimuth = THREE.MathUtils.degToRad(numeric(`${role}-azimuth`) + numeric('rig-angle'));
        const elevation = THREE.MathUtils.degToRad(numeric(`${role}-elevation`));
        const radius = numeric(`${role}-distance`);
        light.position.set(Math.sin(azimuth) * Math.cos(elevation) * radius, Math.sin(elevation) * radius, Math.cos(azimuth) * Math.cos(elevation) * radius);
        light.lookAt(0, 0, 0);
        light.color.set($(`${role}-color`).value);
        light.intensity = $(`${role}-enabled`).checked ? numeric(`${role}-power`) * master : 0;
        light.width = numeric(`${role}-size`); light.height = light.width;
      });
    },
  };
}
