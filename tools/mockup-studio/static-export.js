import * as THREE from 'three';

// Bake the phone once and render only its unlit display on subsequent frames.
// A screen-space visibility mask preserves rounded corners and occlusion by
// the bezel, including edge-on/back views where the display is hidden.
export function createStaticExport({ renderer, composer, scene, phone, screen, camera, texture }) {
  if (!screen) throw new Error('Wait for the phone model to load before exporting.');
  const { width, height } = renderer.domElement;
  const copyCanvas = () => {
    const canvas = document.createElement('canvas'); canvas.width = width; canvas.height = height;
    canvas.getContext('2d').drawImage(renderer.domElement, 0, 0);
    return canvas;
  };
  const original = screen.material;
  const black = new THREE.MeshBasicMaterial({ color: '#000000' });
  const white = new THREE.MeshBasicMaterial({ color: '#ffffff' });
  let base, maskCanvas;
  const materials = [], visibility = [], background = scene.background;
  try {
    screen.material = black;
    composer.render();
    base = copyCanvas();
    phone.traverse(mesh => {
      if (!mesh.isMesh) return;
      materials.push([mesh, mesh.material]);
      mesh.material = mesh === screen ? white : black;
    });
    scene.children.forEach(object => {
      if (object !== phone) { visibility.push([object, object.visible]); object.visible = false; }
    });
    scene.background = new THREE.Color('#000000');
    renderer.render(scene, camera);
    maskCanvas = copyCanvas();
  } finally {
    materials.forEach(([mesh, material]) => { mesh.material = material; });
    visibility.forEach(([object, visible]) => { object.visible = visible; });
    screen.material = original; scene.background = background;
    black.dispose(); white.dispose();
  }
  const output = document.createElement('canvas'); output.width = width; output.height = height;
  const context = output.getContext('2d', { alpha: false });
  const overlay = new THREE.WebGLRenderer({ alpha: true, antialias: true });
  overlay.setPixelRatio(1); overlay.setSize(width, height, false);
  overlay.setClearColor(0x000000, 0);
  const mask = new THREE.CanvasTexture(maskCanvas);
  mask.colorSpace = THREE.NoColorSpace;
  const material = new THREE.MeshBasicMaterial({ map: texture, transparent: true, toneMapped: false });
  material.onBeforeCompile = shader => {
    shader.uniforms.screenMask = { value: mask };
    shader.uniforms.exportSize = { value: new THREE.Vector2(width, height) };
    shader.fragmentShader = 'uniform sampler2D screenMask;\nuniform vec2 exportSize;\n' + shader.fragmentShader;
    shader.fragmentShader = shader.fragmentShader.replace('#include <alphamap_fragment>', '#include <alphamap_fragment>\ndiffuseColor.a *= texture2D(screenMask, gl_FragCoord.xy / exportSize).r;');
  };
  phone.updateMatrixWorld(true);
  const display = new THREE.Mesh(screen.geometry, material);
  display.matrixAutoUpdate = false;
  display.matrix.copy(screen.matrixWorld);
  const overlayScene = new THREE.Scene(); overlayScene.add(display);
  function render() {
    texture.needsUpdate = true;
    overlay.render(overlayScene, camera);
    context.drawImage(base, 0, 0);
    context.drawImage(overlay.domElement, 0, 0);
  }
  render();
  return {
    canvas: output, render,
    dispose() { output.remove(); mask.dispose(); material.dispose(); overlay.dispose(); overlay.forceContextLoss(); },
  };
}
