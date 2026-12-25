import './style.css';
import { createPresetAutosave } from './preset-autosave.js';
import { getExportQuality } from './export-quality.js';
import { createStaticExport } from './static-export.js';
import { createLightingRig } from './lighting.js';
import * as THREE from 'three';
import { RoomEnvironment } from 'three/addons/environments/RoomEnvironment.js';
import { EffectComposer, RenderPass, EffectPass, DepthOfFieldEffect } from 'postprocessing';
import { GLTFLoader } from 'three/addons/loaders/GLTFLoader.js';
import { DRACOLoader } from 'three/addons/loaders/DRACOLoader.js';

const $ = (id) => document.getElementById(id);
const renderMode = new URLSearchParams(location.search).has('render');
if (renderMode) document.body.classList.add('render-mode');
const renderer = new THREE.WebGLRenderer({ antialias: true, preserveDrawingBuffer: true });
renderer.setPixelRatio(renderMode ? 1 : Math.min(devicePixelRatio, 2));
renderer.toneMapping = THREE.NoToneMapping;
renderer.shadowMap.enabled = true;
renderer.shadowMap.type = THREE.PCFSoftShadowMap;
$('viewport').append(renderer.domElement);
const scene = new THREE.Scene();
scene.background = new THREE.Color('#f3f2ef');
const pmrem = new THREE.PMREMGenerator(renderer);
const room = new RoomEnvironment();
scene.environment = pmrem.fromScene(room, .04).texture;
room.dispose();
pmrem.dispose();
const camera = new THREE.PerspectiveCamera(35, .8, .01, 100);
const phone = new THREE.Group();
scene.add(phone);

const video = document.createElement('video');
video.muted = true; video.loop = true; video.playsInline = true; video.preload = 'auto';
const texture = new THREE.VideoTexture(video);
texture.colorSpace = THREE.SRGBColorSpace;
texture.flipY = true;
const screenWidth = 1180, screenHeight = 2556;
let displayMesh;
const draco = new DRACOLoader().setDecoderPath('/draco/');
const loader = new GLTFLoader().setDRACOLoader(draco);
const modelReady = loader.loadAsync('/models/iphone.glb').then(gltf => {
  const model = gltf.scene;
  model.rotation.y = Math.PI;
  const bounds = new THREE.Box3().setFromObject(model);
  const size = bounds.getSize(new THREE.Vector3());
  const center = bounds.getCenter(new THREE.Vector3());
  const scale = 6.3 / size.y;
  model.scale.multiplyScalar(scale);
  model.position.copy(center.multiplyScalar(-scale));
  phone.add(model);
  const viewRotation = phone.rotation.clone();
  phone.rotation.set(0, 0, 0);
  phone.updateMatrixWorld(true);
  
  model.traverse(mesh => {
    if (!mesh.isMesh) return;
    if (['dxCVrUCvYhjVxqy', 'eShKpuMNVJTRrgg'].includes(mesh.material.name)) {
      mesh.material.color.set('#292a2d'); mesh.material.map = null;
      mesh.material.metalness = .8; mesh.material.roughness = .58; mesh.material.roughnessMap = null;
    }
    if (mesh.material.name === 'pIJKfZsazmcpEiU') {
      // The recording contains its own expanding Dynamic Island. Replace the
      // model's punched-out display with a continuous display, keeping the frame.
      const display = new THREE.Box3().setFromObject(mesh);
      const displaySize = display.getSize(new THREE.Vector3());
      const displayCenter = display.getCenter(new THREE.Vector3());
      const w = displaySize.x, h = displaySize.y, r = .33;
      const shape = new THREE.Shape();
      shape.moveTo(-w / 2 + r, -h / 2); shape.lineTo(w / 2 - r, -h / 2);
      shape.quadraticCurveTo(w / 2, -h / 2, w / 2, -h / 2 + r);
      shape.lineTo(w / 2, h / 2 - r); shape.quadraticCurveTo(w / 2, h / 2, w / 2 - r, h / 2);
      shape.lineTo(-w / 2 + r, h / 2); shape.quadraticCurveTo(-w / 2, h / 2, -w / 2, h / 2 - r);
      shape.lineTo(-w / 2, -h / 2 + r); shape.quadraticCurveTo(-w / 2, -h / 2, -w / 2 + r, -h / 2);
      const geometry = new THREE.ShapeGeometry(shape, 64);
      const pos = geometry.attributes.position, uv = geometry.attributes.uv;
      for (let i = 0; i < pos.count; i++) uv.setXY(i, pos.getX(i) / w + .5, pos.getY(i) / h + .5);
      displayMesh = new THREE.Mesh(geometry, new THREE.MeshBasicMaterial({ map: texture, toneMapped: false }));
      displayMesh.position.set(displayCenter.x, displayCenter.y, display.max.z + .002);
      phone.add(displayMesh); mesh.visible = false;
    }
  });
  phone.rotation.copy(viewRotation);
  draco.dispose();
});
const shadowCanvas = document.createElement('canvas');
shadowCanvas.width = shadowCanvas.height = 256;
const shadowContext = shadowCanvas.getContext('2d');
const gradient = shadowContext.createRadialGradient(128, 128, 4, 128, 128, 128);
gradient.addColorStop(0, 'rgba(0,0,0,.16)'); gradient.addColorStop(.5, 'rgba(0,0,0,.06)'); gradient.addColorStop(1, 'rgba(0,0,0,0)');
shadowContext.fillStyle = gradient; shadowContext.fillRect(0, 0, 256, 256);
const floor = new THREE.Mesh(new THREE.PlaneGeometry(6, 4), new THREE.MeshBasicMaterial({ map: new THREE.CanvasTexture(shadowCanvas), transparent: true, depthWrite: false, toneMapped: false }));
floor.rotation.x = -Math.PI / 2; floor.position.y = -3.65; scene.add(floor);
const lightingRig = createLightingRig(scene);
const composer = new EffectComposer(renderer, { multisampling: 4, frameBufferType: THREE.HalfFloatType });
const scenePass = new RenderPass(scene, camera);
const depthOfField = new DepthOfFieldEffect(camera, {
  focusDistance: 11.4, focusRange: .65, bokehScale: 1, resolutionScale: 1,
});
const focusPass = new EffectPass(camera, depthOfField);
composer.addPass(scenePass); composer.addPass(focusPass);
let preset = 'hero', motionTime = 0, exporting = false, stopExport, lockedAxis = null, linkedFocalLength = 55;
const defaultRecording = { id: null, name: 'ios_demo1.mp4' };
let selectedRecording = { ...defaultRecording };
const settingsKey = 'sgym.mockup-studio.settings.v1';
const settingIds = ['pitch', 'yaw', 'tilt', 'pan-x', 'pan-y', 'distance', 'focal-length', 'aspect', 'dof', 'focus', 'focus-range', 'blur', 'light', 'background', 'motion', 'legacy-rendering', 'export-quality', ...lightingRig.ids];
let settingsReady = false, saveTimer, defaultSettings, presetAutosave, activePresetId = '', restoringSettings = false, presetLoading = false;
function currentSettings() {
  return {
    version: 1, preset, lockedAxis, recording: { ...selectedRecording },
    values: Object.fromEntries(settingIds.map(id => {
      const input = $(id);
      const value = input.type === 'checkbox' ? input.checked
        : ['number', 'range'].includes(input.type) ? THREE.MathUtils.clamp(numeric(id), input.min === '' ? -Infinity : Number(input.min), input.max === '' ? Infinity : Number(input.max))
        : input.value;
      return [id, value];
    })),
  };
}
function saveSettings() {
  clearTimeout(saveTimer);
  if (!settingsReady || renderMode) return;
  const settings = currentSettings();
  try { localStorage.setItem(settingsKey, JSON.stringify(settings)); }
  catch { /* Storage can be unavailable; editing and rendering still work. */ }
  if (!restoringSettings && !exporting) presetAutosave?.schedule(activePresetId, settings);
}
function scheduleSettingsSave() {
  if (!settingsReady || renderMode) return;
  clearTimeout(saveTimer);
  saveTimer = setTimeout(saveSettings, 150);
}
async function restoreSettings(settings) {
  if (settings?.version !== 1 || !settings.values || typeof settings.values !== 'object') return;
  restoringSettings = true;
  try {
  preset = ['hero', 'closeup'].includes(settings.preset) ? settings.preset : 'hero';
  for (const id of settingIds) {
    const input = $(id), value = settings.values[id];
    if (input.type === 'checkbox') {
      if (typeof value === 'boolean') input.checked = value;
    } else if (['number', 'range'].includes(input.type)) {
      if (typeof value !== 'number' || !Number.isFinite(value)) continue;
      input.value = String(THREE.MathUtils.clamp(value, input.min === '' ? -Infinity : Number(input.min), input.max === '' ? Infinity : Number(input.max)));
      input.dataset.lastValid = input.value;
    } else if (input.type === 'color') {
      if (typeof value === 'string' && /^#[0-9a-f]{6}$/i.test(value)) input.value = value;
    } else if ([...input.options].some(option => option.value === value)) input.value = value;
  }
  // Restore the lens and distance as a pair without triggering dolly compensation.
  linkedFocalLength = numeric('focal-length');
  clearAlignedView();
  setAxisLock(['x', 'y', 'z'].includes(settings.lockedAxis) ? settings.lockedAxis : null);
  document.querySelectorAll('[data-preset]').forEach(button => button.classList.toggle('active', button.dataset.preset === preset));
  lightingRig.describe();
  resize(); updateLabels(); setView(motionTime);
  if (settings.recording) await selectRecording(settings.recording);
  scheduleSettingsSave();
  } finally { restoringSettings = false; }
}
const numeric = (id) => {
  const input = $(id), value = input.value === '' ? NaN : Number(input.value);
  return Number.isFinite(value) ? value : Number(input.dataset.lastValid || input.defaultValue || 0);
};
function setView(time = 0) {
  const drift = $('motion').checked ? Math.sin(time * .35) : 0;
  phone.rotation.set(THREE.MathUtils.degToRad(numeric('pitch')), THREE.MathUtils.degToRad(numeric('yaw')) + drift * .055, THREE.MathUtils.degToRad(numeric('tilt')));
  const targetY = numeric('pan-y'), targetX = numeric('pan-x');
  camera.position.set(targetX, targetY + .15, numeric('distance'));
  camera.lookAt(targetX, targetY, 0);
  const far = Math.max(100, numeric('distance') * 2 + 20);
  if (camera.far !== far) { camera.far = far; camera.updateProjectionMatrix(); }
  const focalLength = THREE.MathUtils.clamp(numeric('focal-length'), Number($('focal-length').min), Number($('focal-length').max));
  if (Math.abs(camera.getFocalLength() - focalLength) > .001) camera.setFocalLength(focalLength);
  focusPass.enabled = $('dof').checked && numeric('blur') > 0;
  scenePass.renderToScreen = !focusPass.enabled;
  depthOfField.cocMaterial.focusDistance = Math.max(.1, numeric('distance') + numeric('focus'));
  depthOfField.cocMaterial.focusRange = numeric('focus-range');
  depthOfField.bokehScale = numeric('blur') * 6;
  scene.background.set($('background').value);
  lightingRig.update(numeric);
  if (!renderMode) updateGizmo();
}
function resize() {
  if (exporting) return;
  const [aw, ah] = $('aspect').value.split(':').map(Number), aspect = aw / ah;
  const stage = $('stage').getBoundingClientRect();
  const h = Math.min(stage.height, stage.width / aspect), w = h * aspect;
  $('viewport').style.width = `${w}px`; $('viewport').style.height = `${h}px`;
  renderer.setSize(w, h); composer.setSize(w, h);
  camera.aspect = aspect; camera.updateProjectionMatrix();
  const { height } = getExportQuality($('export-quality').value);
  $('resolution').textContent = `${Math.round(height * aspect / 2) * 2} × ${height}`;
}
function updateLabels() {
  for (const id of ['focus', 'focus-range', 'blur', 'light']) {
    const field = $(`${id}-value`);
    if (document.activeElement !== field) field.value = numeric(id).toFixed(1);
  }
}
// Editable readouts retain precise control across the larger slider ranges.
for (const id of ['focus', 'focus-range', 'blur', 'light']) {
  const field = $(`${id}-value`);
  field.addEventListener('input', () => {
    const value = Number(field.value);
    if (field.value !== '' && Number.isFinite(value) && value >= Number(field.min) && value <= Number(field.max)) setNumber($(id), value);
  });
  field.addEventListener('change', () => {
    const value = field.value === '' ? numeric(id) : Number(field.value);
    setNumber($(id), Number.isFinite(value) ? value : numeric(id));
    field.value = numeric(id).toFixed(1);
  });
  field.addEventListener('keydown', e => { if (e.key === 'Enter') field.blur(); });
}
function applyPreset(name) {
  preset = name;
  clearAlignedView();
  setAxisLock(null);
  const values = { 'focus-range': .65, pitch: 5.2, 'pan-x': 0, 'pan-y': name === 'closeup' ? 1.7 : 0, 'focal-length': 55, ...(name === 'closeup' ? { yaw: -32, tilt: 20, distance: 6.8, focus: -.45, blur: .18 } : { yaw: -24, tilt: 12, distance: 12.5, focus: -.25, blur: .05 }) };
  for (const [id, value] of Object.entries(values)) { $(id).value = value; $(id).dataset.lastValid = String(value); }
  linkedFocalLength = numeric('focal-length');
  document.querySelectorAll('[data-preset]').forEach(b => b.classList.toggle('active', b.dataset.preset === name));
  updateLabels(); setView(motionTime);
}
for (const id of ['pitch', 'yaw', 'tilt', 'pan-x', 'pan-y', 'focal-length', 'distance', 'focus', 'focus-range', 'blur', 'light', 'background', 'dof', 'motion']) $(id).addEventListener('input', updateLabels);
$('aspect').addEventListener('change', resize);
$('export-quality').addEventListener('change', resize);
document.querySelectorAll('[data-preset]').forEach(b => b.onclick = () => applyPreset(b.dataset.preset));
window.addEventListener('resize', resize);
function clock(t) { return `${Math.floor(t / 60)}:${String(Math.floor(t % 60)).padStart(2, '0')}`; }
video.addEventListener('loadedmetadata', () => {
  $('timeline').max = video.duration;
  $('clip-info').textContent = `${video.videoWidth} × ${video.videoHeight} · ${clock(video.duration)}`;
  // Center-crop replacements to the phone's aspect, preserving their proportions.
  const ratio = (screenWidth / screenHeight) / (video.videoWidth / video.videoHeight);
  texture.repeat.set(Math.min(1, ratio), Math.min(1, 1 / ratio));
  texture.offset.set((1 - texture.repeat.x) / 2, (1 - texture.repeat.y) / 2);
});
video.addEventListener('error', () => $('status').textContent = 'Recording could not load. Choose an H.264 MP4 using Replace recording.');
$('play').onclick = async () => { if (video.paused) await video.play(); else video.pause(); };
$('timeline').oninput = () => { video.currentTime = numeric('timeline'); motionTime = video.currentTime; };
async function selectRecording(recording) {
  if (!recording || (recording.id !== null && (typeof recording.id !== 'string' || !/^[a-f0-9-]{36}$/.test(recording.id)))) return;
  const next = recording.id === null ? { ...defaultRecording } : { id: recording.id, name: typeof recording.name === 'string' ? recording.name : 'Recording' };
  if (next.id === selectedRecording.id && video.src && video.readyState >= 2) return;
  video.pause();
  cachedFrameExport?.dispose(); cachedFrameExport = null;
  const loading = new Promise((resolve, reject) => {
    const cleanup = () => { clearTimeout(timer); video.removeEventListener('loadeddata', loaded); video.removeEventListener('error', failed); };
    const loaded = () => { cleanup(); resolve(); };
    const failed = () => { cleanup(); reject(new Error('The saved video could not load. Choose the recording again.')); };
    const timer = setTimeout(() => { cleanup(); reject(new Error('The saved recording took too long to load.')); }, 30000);
    video.addEventListener('loadeddata', loaded, { once: true }); video.addEventListener('error', failed, { once: true });
    video.src = next.id ? `/__mockup/recordings/${next.id}` : '/recording.mp4';
  });
  recordingReady = loading;
  await loading;
  selectedRecording = next;
  $('recording-name').textContent = next.name;
  motionTime = 0;
  saveSettings();
  await video.play().catch(() => {});
}
$('upload').onchange = async e => {
  const file = e.target.files[0]; if (!file || exporting) return;
  const previous = { ...selectedRecording };
  $('upload').disabled = true; $('export').disabled = true;
  $('status').textContent = 'Saving the selected recording on this computer…';
  try {
    const response = await fetch('/__mockup/recordings', { method: 'POST',
      headers: { 'Content-Type': file.type || 'application/octet-stream', 'X-Mockup-Recording': '1', 'X-Recording-Name': encodeURIComponent(file.name) }, body: file,
    });
    const result = await response.json().catch(() => ({}));
    if (!response.ok || !result.recording) throw new Error(result.error || 'Could not save the selected recording. Restart the local studio server and try again.');
    await selectRecording(result.recording);
    $('status').textContent = 'Recording saved locally. The selected preset updates automatically.';
  } catch (error) {
    await selectRecording(previous).catch(() => {});
    $('status').textContent = error.message;
  } finally { $('upload').disabled = false; $('export').disabled = false; $('upload').value = ''; }
};
$('default-recording').onclick = async () => {
  if (exporting) return;
  try { await selectRecording(defaultRecording); }
  catch (error) { $('status').textContent = error.message; }
};

function clearAlignedView() {
  document.querySelectorAll('[data-view]').forEach(button => button.classList.remove('active'));
}
function setNumber(input, value) {
  const min = input.min === '' ? -Infinity : Number(input.min);
  const max = input.max === '' ? Infinity : Number(input.max);
  const precision = ['focus', 'focus-range', 'blur', 'light'].includes(input.id) ? 10 : 100;
  input.value = String(Math.round(THREE.MathUtils.clamp(value, min, max) * precision) / precision);
  input.dataset.lastValid = input.value;
  input.dispatchEvent(new Event('input', { bubbles: true }));
}
// Relative dragging keeps precision mode steady even when Shift changes mid-drag.
for (const id of ['focus', 'focus-range', 'blur', 'light']) {
  const input = $(id);
  let drag;
  input.title = 'Hold Shift while dragging for fine adjustment';
  input.style.touchAction = 'none';
  input.addEventListener('pointerdown', e => {
    if (e.button !== 0 || input.disabled) return;
    e.preventDefault();
    input.focus();
    const bounds = input.getBoundingClientRect();
    const min = Number(input.min), max = Number(input.max);
    const width = Math.max(1, bounds.width - 16);
    const value = e.shiftKey ? numeric(id) : min + THREE.MathUtils.clamp((e.clientX - bounds.left - 8) / width, 0, 1) * (max - min);
    drag = { pointerId: e.pointerId, x: e.clientX, value, speed: (max - min) / width };
    input.setPointerCapture(e.pointerId);
    setNumber(input, value);
  });
  input.addEventListener('pointermove', e => {
    if (!drag || drag.pointerId !== e.pointerId) return;
    e.preventDefault();
    drag.value = THREE.MathUtils.clamp(drag.value + (e.clientX - drag.x) * (e.shiftKey ? .01 : drag.speed), Number(input.min), Number(input.max));
    drag.x = e.clientX;
    setNumber(input, drag.value);
  });
  const finishDrag = e => {
    if (!drag || drag.pointerId !== e.pointerId) return;
    drag = null;
    if (input.hasPointerCapture(e.pointerId)) input.releasePointerCapture(e.pointerId);
    input.dispatchEvent(new Event('change', { bubbles: true }));
  };
  input.addEventListener('pointerup', finishDrag);
  input.addEventListener('pointercancel', finishDrag);
  input.addEventListener('lostpointercapture', finishDrag);
}
// Keep the subject's apparent size steady when changing lens length.
$('focal-length').addEventListener('input', () => {
  const lens = $('focal-length'), requested = Number(lens.value);
  if (lens.value === '' || !Number.isFinite(requested) || requested < Number(lens.min) || requested > Number(lens.max)) return;
  if (requested === linkedFocalLength) return;
  const distance = numeric('distance');
  const newDistance = THREE.MathUtils.clamp(distance * requested / linkedFocalLength, Number($('distance').min), Number($('distance').max));
  // Respect distance limits without letting the phone jump in scale.
  const effectiveLens = linkedFocalLength * newDistance / distance;
  if (Math.abs(effectiveLens - requested) > .001) {
    lens.value = String(Math.round(effectiveLens * 100) / 100);
    lens.dataset.lastValid = lens.value;
  }
  linkedFocalLength = Number(lens.value);
  setNumber($('distance'), newDistance);
});
for (const input of document.querySelectorAll('[data-scrub]')) {
  let scrub;
  input.dataset.lastValid = input.value;
  input.addEventListener('input', () => {
    if (input.value !== '' && Number.isFinite(Number(input.value))) input.dataset.lastValid = input.value;
    if (['pitch', 'yaw', 'tilt'].includes(input.id)) { $('motion').checked = false; clearAlignedView(); }
  });
  input.addEventListener('change', () => setNumber(input, numeric(input.id)));
  input.addEventListener('keydown', e => { if (e.key === 'Enter') input.blur(); });
  const field = input.closest('.number-field');
  field.addEventListener('pointerdown', e => {
    if (e.button !== 0 || input.disabled || e.target.closest('[data-axis-lock]')) return;
    scrub = { x: e.clientX, value: numeric(input.id), moved: false, lastX: e.clientX, accumulator: numeric(input.id) };
    field.setPointerCapture(e.pointerId);
  });
  field.addEventListener('pointermove', e => {
    if (!scrub) return;
    if (!scrub.moved && Math.abs(e.clientX - scrub.x) < 3) return;
    e.preventDefault(); input.blur(); scrub.moved = true;
    scrub.accumulator += (e.clientX - scrub.lastX) * Number(input.dataset.scrub) * (e.shiftKey ? .1 : 1);
    scrub.lastX = e.clientX;
    const value = e.ctrlKey ? Math.round(scrub.accumulator / Number(input.dataset.snap || input.step)) * Number(input.dataset.snap || input.step) : scrub.accumulator;
    setNumber(input, value);
  });
  field.addEventListener('pointerup', () => { if (scrub && !scrub.moved) { input.focus(); input.select(); } scrub = null; });
  field.addEventListener('pointercancel', () => { scrub = null; });
}
$('reset-rotation').onclick = () => {
  for (const id of ['pitch', 'yaw', 'tilt']) setNumber($(id), 0);
};
$('reset-view').onclick = () => {
  const values = { 'pan-x': 0, 'pan-y': preset === 'closeup' ? 1.7 : 0, distance: preset === 'closeup' ? 6.8 : 12.5, 'focal-length': 55 };
  // Reset both values together rather than triggering lens compensation.
  for (const [id, value] of Object.entries(values)) { $(id).value = value; $(id).dataset.lastValid = String(value); }
  linkedFocalLength = values['focal-length'];
  scheduleSettingsSave();
};
function alignView(view) {
  if (exporting) return;
  setAxisLock(null);
  const values = { front: [0, 0, 0], back: [0, 180, 0], right: [0, -90, 0], left: [0, 90, 0], top: [90, 0, 0], bottom: [-90, 0, 0] }[view];
  ['pitch', 'yaw', 'tilt'].forEach((id, i) => setNumber($(id), values[i]));
  document.querySelector(`[data-view="${view}"]`)?.classList.add('active');
}
for (const button of document.querySelectorAll('[data-view]')) button.onclick = () => alignView(button.dataset.view);
function setAxisLock(axis) {
  lockedAxis = axis;
  scheduleSettingsSave();
  if (axis) $('motion').checked = false;
  document.querySelectorAll('[data-axis-lock]').forEach(button => button.setAttribute('aria-pressed', String(button.dataset.axisLock === axis)));
  $('free-orbit').textContent = axis ? `${axis.toUpperCase()} axis locked` : 'Free orbit';
  $('free-orbit').classList.toggle('locked', Boolean(axis));
  document.querySelector('.hint').textContent = axis ? `Drag to rotate on ${axis.toUpperCase()} · Escape to unlock · Shift + drag to pan` : 'Drag to rotate · Shift + drag to pan · scroll to zoom';
}
for (const button of document.querySelectorAll('[data-axis-lock]')) button.onclick = () => {
  if (!exporting) setAxisLock(lockedAxis === button.dataset.axisLock ? null : button.dataset.axisLock);
};
$('free-orbit').onclick = () => setAxisLock(null);
window.addEventListener('keydown', e => {
  if (exporting || presetLoading || e.ctrlKey || e.metaKey || e.altKey || e.target.closest('input, select, textarea, [contenteditable]')) return;
  const axis = e.key.toLowerCase();
  if (['x', 'y', 'z'].includes(axis)) { e.preventDefault(); setAxisLock(lockedAxis === axis ? null : axis); }
  if (e.key === 'Escape') setAxisLock(null);
});
const svgNS = 'http://www.w3.org/2000/svg';
const cubeVertices = [[-1,-1,-1],[1,-1,-1],[1,1,-1],[-1,1,-1],[-1,-1,1],[1,-1,1],[1,1,1],[-1,1,1]];
const cubeFaces = [
  { view:'back', indices:[0,3,2,1], normal:[0,0,-1] },
  { view:'front', indices:[4,5,6,7], normal:[0,0,1] },
  { view:'left', indices:[0,4,7,3], normal:[-1,0,0] },
  { view:'right', indices:[1,2,6,5], normal:[1,0,0] },
  { view:'top', indices:[3,7,6,2], normal:[0,1,0] },
  { view:'bottom', indices:[0,1,5,4], normal:[0,-1,0] },
];
const svg = $('gizmo-scene');
const sphere = document.createElementNS(svgNS, 'circle');
sphere.setAttribute('cx',62);sphere.setAttribute('cy',62);sphere.setAttribute('r',48);sphere.setAttribute('fill','#ffffffa8');sphere.setAttribute('stroke','#dce2e7');svg.append(sphere);
const lines = ['x','y','z'].map(axis => {
  const line = document.createElementNS(svgNS,'line');line.setAttribute('x1',62);line.setAttribute('y1',62);line.setAttribute('stroke',{x:'#c67178',y:'#7c9f7a',z:'#749ac3'}[axis]);line.setAttribute('stroke-width',2);svg.append(line);return line;
});
const faceElements = cubeFaces.map(face => {
  const el = document.createElementNS(svgNS,'polygon');el.classList.add('gizmo-face');el.dataset.gizmoView = face.view;el.setAttribute('role','button');el.setAttribute('tabindex','0');el.setAttribute('aria-label',`${face.view} view`);svg.append(el);
  el.addEventListener('click', () => { if (!suppressGizmoClick) alignView(face.view); });
  el.addEventListener('keydown', e => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); alignView(face.view); } });return el;
});
function updateGizmo() {
  const orientation = new THREE.Quaternion().copy(camera.quaternion).invert().multiply(phone.quaternion);
  const project = (vector, scale) => {
    const v = new THREE.Vector3(...vector).applyQuaternion(orientation);
    return { x:62+v.x*scale, y:62-v.y*scale, z:v.z };
  };
  const vertices = cubeVertices.map(v => project(v,17));
  cubeFaces.map((face,i) => {
    const el = faceElements[i], normal = project(face.normal,1);
    el.setAttribute('points',face.indices.map(index => `${vertices[index].x},${vertices[index].y}`).join(' '));
    el.setAttribute('fill', `hsl(210 12% ${79 + Math.max(0,normal.z)*15}%)`);
    el.style.display = normal.z > .001 ? '' : 'none';
    el.setAttribute('tabindex',normal.z > .001 ? '0' : '-1');
    return {el,z:normal.z};
  }).sort((a,b)=>a.z-b.z).forEach(({el})=>svg.append(el));
  [[1,0,0],[0,1,0],[0,0,1]].forEach((vector,i) => {
    const p = project(vector,43), axis = ['x','y','z'][i];
    // Keep nearly camera-facing handles outside the cube's clickable faces.
    let dx = p.x-62, dy = p.y-62, radius = Math.hypot(dx,dy);
    if (radius < 12) { [dx,dy] = {x:[-1,0],y:[0,-1],z:[1,-1]}[axis]; radius = Math.hypot(dx,dy); }
    p.x = 62+dx/radius*43; p.y = 62+dy/radius*43;
    lines[i].setAttribute('x2',p.x);lines[i].setAttribute('y2',p.y);
    const button = document.querySelector(`.gizmo-axis[data-axis-lock="${axis}"]`);
    button.style.left = `${p.x}px`;button.style.top = `${p.y}px`;button.style.zIndex = p.z >= 0 ? 3 : 1;
    button.style.opacity = p.z >= 0 ? 1 : .7;
  });
}
let dragging, suppressGizmoClick = false, pickingFocus = false;
$('pick-focus').onclick = () => {
  pickingFocus = !pickingFocus;
  $('pick-focus').setAttribute('aria-pressed',String(pickingFocus));
  renderer.domElement.style.cursor = pickingFocus ? 'crosshair' : '';
  $('pick-focus').textContent = pickingFocus ? 'Click a point on the phone…' : 'Pick focus on phone';
};
function pickFocus(e) {
  const bounds = renderer.domElement.getBoundingClientRect();
  const pointer = new THREE.Vector2((e.clientX-bounds.left)/bounds.width*2-1, -(e.clientY-bounds.top)/bounds.height*2+1);
  const ray = new THREE.Raycaster();
  scene.updateMatrixWorld(true);ray.setFromCamera(pointer,camera);
  const hit = ray.intersectObject(phone,true).find(hit => hit.object.visible && hit.object.material?.visible !== false);
  if (!hit) return;
  setNumber($('focus'), camera.position.distanceTo(hit.point)-numeric('distance'));
  $('dof').checked = true;
  if (numeric('blur') === 0) setNumber($('blur'), .18);
  $('pick-focus').click();
  scheduleSettingsSave();
}
function beginDrag(e) {
  if (exporting || e.button !== 0) return;
  if (pickingFocus && e.currentTarget === renderer.domElement) { pickFocus(e); return; }
  suppressGizmoClick = false;
  dragging = { x:e.clientX, y:e.clientY, pitch:numeric('pitch'), yaw:numeric('yaw'), tilt:numeric('tilt'), panX:numeric('pan-x'), panY:numeric('pan-y'), pan:e.shiftKey, axis:lockedAxis };
  e.currentTarget.setPointerCapture(e.pointerId);
}
function moveDrag(e) {
  if (!dragging || exporting) return;
  const dx = e.clientX-dragging.x, dy=e.clientY-dragging.y;
  if (Math.abs(dx)+Math.abs(dy)<3) return;
  suppressGizmoClick = true;
  if (dragging.pan) {
    const scale = 2*numeric('distance')*Math.tan(THREE.MathUtils.degToRad(camera.fov/2))/renderer.domElement.clientHeight;
    setNumber($('pan-x'),dragging.panX-dx*scale);setNumber($('pan-y'),dragging.panY+dy*scale);
  } else if (dragging.axis) {
    const id = {x:'pitch',y:'yaw',z:'tilt'}[dragging.axis];
    const delta = dragging.axis === 'x' ? dy-dx : dx-dy;
    setNumber($(id),dragging[id]+delta*.25);
  } else {
    setNumber($('yaw'),dragging.yaw+dx*.18);setNumber($('pitch'),dragging.pitch+dy*.18);
  }
}
for (const surface of [renderer.domElement,svg]) {
  surface.addEventListener('pointerdown',beginDrag);surface.addEventListener('pointermove',moveDrag);
  surface.addEventListener('pointerup',()=>dragging=null);surface.addEventListener('pointercancel',()=>{dragging=null;suppressGizmoClick=false;});
}
renderer.domElement.addEventListener('wheel',e=>{e.preventDefault();if(!exporting)setNumber($('distance'),numeric('distance')+e.deltaY*.005);},{passive:false});
function download(blob, name) {
  const url = URL.createObjectURL(blob), a = document.createElement('a'); a.href = url; a.download = name; a.click(); setTimeout(() => URL.revokeObjectURL(url), 30000);
}
function exportSize() {
  const [aw, ah] = $('aspect').value.split(':').map(Number);
  const { height } = getExportQuality($('export-quality').value);
  const width = Math.round(height * aw / ah / 2) * 2;
  renderer.setPixelRatio(1);
  renderer.setSize(width, height, false); composer.setSize(width, height);
}
function restoreSize() {
  const ratio = Math.min(devicePixelRatio, 2); renderer.setPixelRatio(ratio); resize();
}
$('snapshot').onclick = () => {
  exportSize(); composer.render();
  renderer.domElement.toBlob(blob => { if (blob) download(blob, 'sgym-mockup.png'); });
  restoreSize();
};
$('export').onclick = async () => {
  if (exporting) { stopExport?.(); return; }
  if (!Number.isFinite(video.duration)) { $('status').textContent = 'Wait for the recording to load before exporting.'; return; }
  if (typeof renderer.domElement.toBlob !== 'function') { $('status').textContent = 'Use npm run render for MP4 export in this browser.'; return; }
  exporting = true;
  const locked = [...document.querySelectorAll('input, select, button')].filter(el => el.id !== 'export');
  const wasLoop = video.loop;
  const legacy = $('legacy-rendering').checked;
  let staticExport, produced = 0, exportId = '', finished = false, stopRequested = false;
  stopExport = () => { stopRequested = true; };
  try {
    locked.forEach(el => el.disabled = true); $('export').textContent = 'Stop & save';
    $('status').textContent = 'Preparing video export…';
    // Renderer setup can fail too, so it must share the cleanup path.
    await ready; await recordingReady;
    video.pause(); video.loop = false; await seek(0); motionTime = 0;
    exportSize(); setView(0);
    const canvas = legacy ? renderer.domElement : (() => {
      staticExport = createStaticExport({ renderer, composer, scene, phone, screen: displayMesh, camera, texture });
      staticExport.canvas.className = 'export-preview';
      $('viewport').append(staticExport.canvas);
      return staticExport.canvas;
    })();
    if (legacy) composer.render();
    const src = new URL(video.currentSrc || video.src, location.origin).pathname;
    const rateResponse = await fetch(`/api/source-fps?src=${encodeURIComponent(src)}`);
    const rateText = await rateResponse.text();
    if (!rateResponse.ok) throw new Error(rateText || 'Could not read the recording frame rate.');
    const rate = JSON.parse(rateText);
    const exportFps = rate.fps;
    const frameCount = Math.max(1, Number(rate.frames) || Math.round(video.duration * exportFps));
    const fpsLabel = Math.abs(exportFps - Math.round(exportFps)) < 0.05 ? String(Math.round(exportFps)) : exportFps.toFixed(2);
    const startResponse = await fetch('/api/export-mp4/start', {
      method: 'POST', headers: { 'X-Mockup-Export': '1', 'X-Mockup-Quality': $('export-quality').value, 'X-Mockup-Fps': rate.ffmpeg },
    });
    const startText = await startResponse.text();
    if (!startResponse.ok) throw new Error(startText || 'Could not start the export.');
    exportId = JSON.parse(startText).id;
    // Each frame is its own request. A streaming upload stalls in the browser after the first frame.
    for (let frame = 0; frame < frameCount && !stopRequested; frame++) {
      const time = Math.min(frame / exportFps, Math.max(0, video.duration - 0.001));
      await seek(time);
      motionTime = time;
      texture.needsUpdate = true;
      if (staticExport) staticExport.render();
      else { setView(time); composer.render(); }
      const blob = await new Promise((resolve, reject) => {
        canvas.toBlob(value => value ? resolve(value) : reject(new Error('Could not capture an export frame.')), 'image/jpeg', 0.95);
      });
      const frameResponse = await fetch(`/api/export-mp4/frame?id=${encodeURIComponent(exportId)}`, {
        method: 'POST', headers: { 'Content-Type': 'image/jpeg', 'X-Mockup-Export': '1' }, body: blob,
      });
      if (!frameResponse.ok) throw new Error(await frameResponse.text() || 'Could not save an export frame.');
      produced = frame + 1;
      $('status').textContent = `Rendering frame ${produced} of ${frameCount} at ${fpsLabel} fps. Keep this tab open.`;
    }
    if (!produced) { $('status').textContent = 'Export canceled.'; return; }
    $('export').disabled = true; $('export').textContent = 'Encoding MP4…';
    $('status').textContent = 'Finishing a QuickTime-compatible MP4 on your computer…';
    const response = await fetch(`/api/export-mp4/finish?id=${encodeURIComponent(exportId)}`, {
      method: 'POST', headers: { 'X-Mockup-Export': '1' },
      signal: AbortSignal.timeout(15 * 60 * 1000),
    });
    finished = true;
    if (!response.ok) {
      const message = await response.text();
      if (stopRequested && !produced) { $('status').textContent = 'Export canceled.'; return; }
      throw new Error(message || 'MP4 conversion failed.');
    }
    if (!response.headers.get('content-type')?.startsWith('video/mp4')) throw new Error('Restart the local studio server to enable MP4 encoding.');
    const mp4 = await response.blob();
    if (!mp4.size) throw new Error('The encoded video is empty.');
    download(mp4, 'sgym-mockup.mp4');
    $('status').textContent = 'Video saved. Export contains the phone scene, without controls or audio.';
  } catch (error) {
    $('status').textContent = `Export failed: ${error.message}`;
  } finally {
    if (exportId && !finished) await fetch(`/api/export-mp4/cancel?id=${encodeURIComponent(exportId)}`, { method: 'POST', headers: { 'X-Mockup-Export': '1' } }).catch(() => {});
    staticExport?.dispose(); video.pause(); video.loop = wasLoop;
    exporting = false; stopExport = null; locked.forEach(el => el.disabled = false); $('export').disabled = false; $('export').textContent = 'Export video'; restoreSize();
  }
};

async function seek(time) {
  if (Math.abs(video.currentTime - time) < .00001 && video.readyState >= 2) return;
  await new Promise((resolve, reject) => {
    const timer = setTimeout(() => { video.removeEventListener('seeked', done); reject(new Error('Video seek timed out')); }, 15000);
    function done() { clearTimeout(timer); resolve(); }
    video.addEventListener('seeked', done, { once: true }); video.currentTime = time;
  });
}
const videoReady = new Promise((resolve, reject) => { video.addEventListener('loadeddata', resolve, { once: true }); video.addEventListener('error', reject, { once: true }); });
video.src = '/recording.mp4';
let recordingReady = videoReady;
videoReady.catch(() => {});
const ready = modelReady;
let cachedFrameExport;
window.mockup = {
  get ready() { return Promise.all([ready, recordingReady]); },
  duration: () => video.duration,
  configure(config) {
    cachedFrameExport?.dispose(); cachedFrameExport = null;
    if (config.preset) applyPreset(config.preset);
    if (config['lighting-preset']) lightingRig.apply(config['lighting-preset']);
    if (config.aspect && ![...$('aspect').options].some(o => o.value === config.aspect)) $('aspect').add(new Option(config.aspect, config.aspect));
    for (const [key, value] of Object.entries(config)) if ($(key)) { if ($(key).type === 'checkbox') $(key).checked = value; else $(key).value = value; }
    linkedFocalLength = numeric('focal-length');
    resize(); updateLabels();
  },
  async frame(time) {
    await ready; await recordingReady; video.pause(); await seek(Math.min(time, video.duration - .04)); texture.needsUpdate = true;
    if ($('legacy-rendering').checked) { setView(time); composer.render(); return renderer.domElement.toDataURL('image/png'); }
    if (!cachedFrameExport) {
      setView(0);
      cachedFrameExport = createStaticExport({ renderer, composer, scene, phone, screen: displayMesh, camera, texture });
    }
    cachedFrameExport.render();
    return cachedFrameExport.canvas.toDataURL('image/png');
  },
};
applyPreset('hero'); resize(); updateLabels();
defaultSettings = currentSettings();
if (!renderMode) {
  try { await restoreSettings(JSON.parse(localStorage.getItem(settingsKey))); }
  catch {
    await selectRecording(defaultRecording).catch(() => {});
    $('status').textContent = 'The saved recording was unavailable; the default recording is loaded.';
  }
  settingsReady = true;
  document.addEventListener('input', e => { if (settingIds.includes(e.target.id)) scheduleSettingsSave(); });
  document.addEventListener('change', e => { if (settingIds.includes(e.target.id)) scheduleSettingsSave(); });
  window.addEventListener('pagehide', () => { saveSettings(); void presetAutosave?.flush(); });
  const presetSelect = $('saved-presets');
  const selectedPresetKey = `${settingsKey}.selected-preset`;
  presetAutosave = createPresetAutosave(async (id, settings) => {
    const response = await fetch(`/__mockup/presets?id=${encodeURIComponent(id)}`, {
      method: 'PATCH', headers: { 'Content-Type': 'application/json' }, keepalive: true,
      body: JSON.stringify({ settings }),
    });
    const result = await response.json();
    if (!response.ok) throw new Error(result.error || 'Could not auto-update preset.');
  }, (id, state, error) => {
    if (presetSelect.value !== id) return;
    const name = presetSelect.selectedOptions[0]?.textContent || 'Preset';
    $('preset-status').textContent = state === 'pending' ? `Saving changes to “${name}”…`
      : state === 'saved' ? `“${name}” auto-updated.` : `Auto-update failed: ${error.message}`;
  });
  function presetSelectionChanged() {
    for (const id of ['load-preset', 'update-preset', 'delete-preset']) $(id).disabled = !presetSelect.value;
    try { localStorage.setItem(selectedPresetKey, presetSelect.value); } catch { /* Storage may be unavailable. */ }
  }
  async function activatePreset(id) {
    if (presetLoading) return;
    presetLoading = true;
    const controls = [...document.querySelectorAll('input, select, button')].map(el => [el, el.disabled]);
    controls.forEach(([el]) => el.disabled = true);
    $('viewport').style.pointerEvents = 'none';
    try {
      saveSettings();
      await presetAutosave.flush();
      activePresetId = '';
      if (id) await loadSelectedPreset(id);
      else $('preset-status').textContent = 'No preset selected. Changes are saved locally.';
    } finally {
      presetLoading = false;
      controls.forEach(([el, disabled]) => el.disabled = disabled);
      $('viewport').style.pointerEvents = '';
      presetSelectionChanged();
    }
  }
  presetSelect.addEventListener('change', () => activatePreset(presetSelect.value));
  async function refreshPresets(selectId) {
    if (selectId === undefined) {
      try { selectId = localStorage.getItem(selectedPresetKey) || ''; } catch { selectId = ''; }
    }
    try {
      const response = await fetch('/__mockup/presets');
      if (!response.ok) throw new Error((await response.json()).error || 'Could not read saved presets.');
      const { presets } = await response.json();
      presetSelect.replaceChildren(new Option(presets.length ? 'Choose a saved preset…' : 'No saved presets', ''));
      for (const item of presets) presetSelect.add(new Option(item.name, item.id));
      presetSelect.value = selectId;
      activePresetId = presetSelect.value;
      presetSelectionChanged();
      $('preset-status').textContent = presets.length ? `${presets.length} preset${presets.length === 1 ? '' : 's'} saved on this computer.` : 'Presets are stored locally on this computer.';
    } catch (error) {
      $('preset-status').textContent = `${error.message} Restart the studio server if preset storage is unavailable.`;
    }
  }
  $('save-preset').onclick = () => {
    $('preset-name').value = '';
    $('preset-dialog').showModal();
    $('preset-name').focus();
  };
  $('preset-form').addEventListener('submit', async event => {
    event.preventDefault();
    if (event.submitter?.value === 'cancel') { $('preset-dialog').close(); return; }
    const name = $('preset-name').value.trim();
    if (!name) return;
    try {
      const response = await fetch('/__mockup/presets', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ name, settings: currentSettings() }) });
      const result = await response.json();
      if (!response.ok) throw new Error(result.error || 'Could not save preset.');
      $('preset-dialog').close();
      await refreshPresets(result.preset.id);
      presetAutosave.markSaved(result.preset.id, result.preset.settings);
      $('preset-status').textContent = `Saved “${result.preset.name}” on this computer.`;
    } catch (error) { $('preset-status').textContent = error.message; }
  });
  async function loadSelectedPreset(id) {
    if (!id) return;
    clearTimeout(saveTimer);
    activePresetId = '';
    try {
      const response = await fetch('/__mockup/presets');
      if (!response.ok) throw new Error('Could not load saved presets.');
      const { presets } = await response.json();
      const saved = presets.find(item => item.id === id);
      if (!saved) throw new Error('That preset was not found.');
      await restoreSettings(saved.settings);
      activePresetId = id;
      presetAutosave.markSaved(id, currentSettings());
      saveSettings();
      $('preset-status').textContent = `Loaded “${saved.name}”. Changes save automatically.`;
    } catch (error) { $('preset-status').textContent = error.message; }
  }
  $('load-preset').onclick = () => activatePreset(presetSelect.value);
  $('update-preset').onclick = async () => {
    const id = presetSelect.value;
    if (!id) return;
    $('update-preset').disabled = true;
    try {
      await presetAutosave.flush();
      const response = await fetch(`/__mockup/presets?id=${encodeURIComponent(id)}`, {
        method: 'PATCH', headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ settings: currentSettings() }),
      });
      const result = await response.json();
      if (!response.ok) throw new Error(result.error || 'Could not update preset.');
      saveSettings();
      await refreshPresets(id);
      presetAutosave.markSaved(id, result.preset.settings);
      $('preset-status').textContent = `Updated “${result.preset.name}” with all current settings.`;
    } catch (error) { $('preset-status').textContent = error.message; }
    finally { presetSelectionChanged(); }
  };
  $('delete-preset').onclick = async () => {
    const id = presetSelect.value;
    if (!id) return;
    try {
      await presetAutosave.flush();
      const response = await fetch(`/__mockup/presets?id=${encodeURIComponent(id)}`, { method: 'DELETE' });
      const result = await response.json();
      if (!response.ok) throw new Error(result.error || 'Could not delete preset.');
      await refreshPresets('');
    } catch (error) { $('preset-status').textContent = error.message; }
  };
  await refreshPresets();
  if (activePresetId) presetAutosave.markSaved(activePresetId, currentSettings());
  $('reset-settings').onclick = async () => {
    if (pickingFocus) $('pick-focus').click();
    await restoreSettings(defaultSettings);
    saveSettings();
    $('status').textContent = 'All settings reset to defaults.';
  };
  ready.then(() => video.play()).catch(() => { $('status').textContent = 'Press Play to start the recording.'; });
  renderer.setAnimationLoop(() => {
    motionTime = video.currentTime; if (!exporting) { setView(motionTime); composer.render(); }
    $('timeline').value = video.currentTime; $('time').textContent = clock(video.currentTime);
    $('play').textContent = video.paused ? 'Play' : 'Pause';
  });
}
