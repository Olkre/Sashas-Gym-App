"use node";

import { PNG } from "pngjs";

/** Match the visible extent of the bundled exercise artwork, on a square canvas. */
const ICON_FILL = 0.95;
const ICON_SIZE = 512;

/** Remove the white matte, then normalize the silhouette rather than its empty canvas. */
export function exerciseIconMask(bytes: Buffer): Buffer {
  if (bytes.length < 33 || bytes.length > 8_000_000 || bytes.subarray(0, 8).toString("hex") !== "89504e470d0a1a0a") {
    throw new Error("Invalid image response");
  }
  const width = bytes.readUInt32BE(16);
  const height = bytes.readUInt32BE(20);
  if (!width || !height || width > 4096 || height > 4096 || width * height > 4_194_304) {
    throw new Error("Unexpected icon dimensions");
  }
  const input = PNG.sync.read(bytes);
  const mask = new Uint8Array(width * height);
  let minX = width, minY = height, maxX = -1, maxY = -1, visible = 0;
  for (let y = 0; y < height; y++) {
    for (let x = 0; x < width; x++) {
      const index = y * width + x;
      const offset = index * 4;
      const luminance = 0.2126 * input.data[offset] + 0.7152 * input.data[offset + 1] + 0.0722 * input.data[offset + 2];
      const alpha = Math.round(Math.max(0, Math.min(1, (235 - luminance) / 215)) * input.data[offset + 3]);
      mask[index] = alpha;
      if (alpha > 128) visible++;
      if (alpha > 16) {
        minX = Math.min(minX, x); maxX = Math.max(maxX, x);
        minY = Math.min(minY, y); maxY = Math.max(maxY, y);
      }
    }
  }
  const coverage = visible / (width * height);
  if (coverage < 0.005 || coverage > 0.85 || maxX < minX) throw new Error("Image did not contain a usable silhouette");

  const cropWidth = maxX - minX + 1, cropHeight = maxY - minY + 1;
  const scale = ICON_SIZE * ICON_FILL / Math.max(cropWidth, cropHeight);
  const drawWidth = Math.max(1, Math.round(cropWidth * scale));
  const drawHeight = Math.max(1, Math.round(cropHeight * scale));
  const left = Math.floor((ICON_SIZE - drawWidth) / 2), top = Math.floor((ICON_SIZE - drawHeight) / 2);
  const output = new PNG({ width: ICON_SIZE, height: ICON_SIZE });
  output.data.fill(0);
  const sample = (x: number, y: number) => mask[Math.max(minY, Math.min(maxY, y)) * width + Math.max(minX, Math.min(maxX, x))];
  for (let y = 0; y < drawHeight; y++) {
    for (let x = 0; x < drawWidth; x++) {
      let alpha = 0;
      if (scale > 1) {
        // Smooth enlargement of an existing small silhouette.
        const sx = minX + (x + 0.5) * cropWidth / drawWidth - 0.5;
        const sy = minY + (y + 0.5) * cropHeight / drawHeight - 0.5;
        const x0 = Math.floor(sx), y0 = Math.floor(sy), fx = sx - x0, fy = sy - y0;
        alpha = sample(x0, y0) * (1 - fx) * (1 - fy) + sample(x0 + 1, y0) * fx * (1 - fy)
          + sample(x0, y0 + 1) * (1 - fx) * fy + sample(x0 + 1, y0 + 1) * fx * fy;
      } else {
        // Area sampling preserves thin equipment lines when reducing large artwork.
        const x0 = minX + x * cropWidth / drawWidth, x1 = minX + (x + 1) * cropWidth / drawWidth;
        const y0 = minY + y * cropHeight / drawHeight, y1 = minY + (y + 1) * cropHeight / drawHeight;
        for (let sy = Math.floor(y0); sy < Math.ceil(y1); sy++) {
          for (let sx = Math.floor(x0); sx < Math.ceil(x1); sx++) {
            const area = (Math.min(x1, sx + 1) - Math.max(x0, sx)) * (Math.min(y1, sy + 1) - Math.max(y0, sy));
            alpha += sample(sx, sy) * area;
          }
        }
        alpha /= (x1 - x0) * (y1 - y0);
      }
      output.data[((top + y) * ICON_SIZE + left + x) * 4 + 3] = Math.round(alpha);
    }
  }
  return PNG.sync.write(output);
}
