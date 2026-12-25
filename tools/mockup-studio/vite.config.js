import { defineConfig } from 'vite';
import { recordingStorePlugin } from './recording-store.js';
import { videoExportPlugin } from './scripts/video-export.mjs';
import { presetStorePlugin } from './preset-store.js';

export default defineConfig({ plugins: [presetStorePlugin(), recordingStorePlugin(), videoExportPlugin()] });
