import fs from 'fs';
import path from 'path';
import { fileURLToPath } from 'url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

const projectRoot = path.join(__dirname, '..');

const pathsToPatch = {
  src: path.join(projectRoot, 'node_modules/bezier-easing-editor/src/BezierEditor.js'),
  lib: path.join(projectRoot, 'node_modules/bezier-easing-editor/lib/BezierEditor.js')
};

console.log('--- Starting bezier-easing-editor React 19 Patch ---');

// 1. Patch src/BezierEditor.js
if (fs.existsSync(pathsToPatch.src)) {
  let content = fs.readFileSync(pathsToPatch.src, 'utf8');
  let originalContent = content;

  // Replace positionForEvent rect read
  content = content.replace(
    'const rect = this.refs.root.getBoundingClientRect();',
    'const rect = (this.root || this.refs.root).getBoundingClientRect();'
  );

  // Replace svg element ref assignment
  content = content.replace(
    'ref="root"',
    'ref={el => { this.root = el; }}'
  );

  if (content !== originalContent) {
    fs.writeFileSync(pathsToPatch.src, content, 'utf8');
    console.log('Successfully patched src/BezierEditor.js');
  } else {
    console.log('src/BezierEditor.js was already patched or could not find targets');
  }
} else {
  console.log('src/BezierEditor.js does not exist');
}

// 2. Patch lib/BezierEditor.js
if (fs.existsSync(pathsToPatch.lib)) {
  let content = fs.readFileSync(pathsToPatch.lib, 'utf8');
  let originalContent = content;

  // Replace positionForEvent rect read
  content = content.replace(
    'var rect = _this.refs.root.getBoundingClientRect();',
    'var rect = (_this.root || _this.refs.root).getBoundingClientRect();'
  );

  // Replace svg element ref assignment
  content = content.replace(
    'ref: "root",',
    'ref: function ref(el) { _this.root = el; },'
  );

  if (content !== originalContent) {
    fs.writeFileSync(pathsToPatch.lib, content, 'utf8');
    console.log('Successfully patched lib/BezierEditor.js');
  } else {
    console.log('lib/BezierEditor.js was already patched or could not find targets');
  }
} else {
  console.log('lib/BezierEditor.js does not exist');
}

console.log('--- Finished bezier-easing-editor React 19 Patch ---');
