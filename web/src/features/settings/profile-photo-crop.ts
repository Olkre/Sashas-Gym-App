export type CropPoint = { x: number; y: number }
export type CropSize = { width: number; height: number }
export type CropSourceRect = {
  x: number
  y: number
  size: number
  outputSize: number
}

export const PROFILE_CROP_MIN_ZOOM = 1
export const PROFILE_CROP_MAX_ZOOM = 4
export const PROFILE_CROP_MAX_OUTPUT_SIDE = 1024

export function computeBaseScale(image: CropSize, cropSide: number): number {
  if (image.width <= 0 || image.height <= 0 || cropSide <= 0) return 1
  return Math.max(cropSide / image.width, cropSide / image.height)
}

export function clampCropOffset(
  offset: CropPoint,
  image: CropSize,
  cropSide: number,
  zoom: number,
): CropPoint {
  const scale = computeBaseScale(image, cropSide) * Math.max(PROFILE_CROP_MIN_ZOOM, zoom)
  const maxX = Math.max(0, (image.width * scale - cropSide) / 2)
  const maxY = Math.max(0, (image.height * scale - cropSide) / 2)
  return {
    x: Math.min(maxX, Math.max(-maxX, offset.x)) || 0,
    y: Math.min(maxY, Math.max(-maxY, offset.y)) || 0,
  }
}

export function scaleOffsetForZoom(
  offset: CropPoint,
  oldZoom: number,
  newZoom: number,
  image: CropSize,
  cropSide: number,
): CropPoint {
  const clampedZoom = Math.min(PROFILE_CROP_MAX_ZOOM, Math.max(PROFILE_CROP_MIN_ZOOM, newZoom))
  const ratio = oldZoom > 0 ? clampedZoom / oldZoom : 1
  return clampCropOffset(
    { x: offset.x * ratio, y: offset.y * ratio },
    image,
    cropSide,
    clampedZoom,
  )
}

export function computeCropSourceRect(
  image: CropSize,
  cropSide: number,
  zoom: number,
  offset: CropPoint,
  maxOutputSize = PROFILE_CROP_MAX_OUTPUT_SIDE,
): CropSourceRect {
  const clampedZoom = Math.min(PROFILE_CROP_MAX_ZOOM, Math.max(PROFILE_CROP_MIN_ZOOM, zoom))
  const scale = computeBaseScale(image, cropSide) * clampedZoom
  const size = Math.min(image.width, image.height, cropSide / scale)
  const centerX = image.width / 2 - offset.x / scale
  const centerY = image.height / 2 - offset.y / scale
  const x = Math.min(Math.max(0, centerX - size / 2), Math.max(0, image.width - size))
  const y = Math.min(Math.max(0, centerY - size / 2), Math.max(0, image.height - size))
  const outputSize = Math.min(maxOutputSize, Math.max(1, Math.round(size)))
  return { x, y, size, outputSize }
}
