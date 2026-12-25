export const exportQualities = {
  standard: { height: 1350, bitrate: 16_000_000, crf: 18, preset: 'fast' },
  high: { height: 2160, bitrate: 40_000_000, crf: 16, preset: 'medium' },
  ultra: { height: 3240, bitrate: 80_000_000, crf: 14, preset: 'medium' },
};
export const getExportQuality = name => Object.hasOwn(exportQualities, name) ? exportQualities[name] : exportQualities.standard;
