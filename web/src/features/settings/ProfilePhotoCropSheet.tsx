import { useCallback, useEffect, useRef, useState, type PointerEvent as ReactPointerEvent } from 'react'
import { RotateCcw, ZoomIn, ZoomOut } from 'lucide-react'
import { SettingsModal } from './SettingsModal'
import {
  PROFILE_CROP_MAX_ZOOM,
  PROFILE_CROP_MIN_ZOOM,
  clampCropOffset,
  computeBaseScale,
  computeCropSourceRect,
  scaleOffsetForZoom,
  type CropPoint,
  type CropSize,
} from './profile-photo-crop'

export type PendingCropPhoto = {
  file: File
  url: string
}

function pointerDistance(a: CropPoint, b: CropPoint): number {
  return Math.hypot(a.x - b.x, a.y - b.y)
}

function ProfilePhotoCropBody({
  photoUrl,
  busy,
  onCancel,
  onConfirm,
}: {
  photoUrl: string
  busy: boolean
  onCancel: () => void
  onConfirm: (blob: Blob) => void
}) {
  const [imageSize, setImageSize] = useState<CropSize | null>(null)
  const [cropSide, setCropSide] = useState(260)
  const [zoom, setZoom] = useState(PROFILE_CROP_MIN_ZOOM)
  const [offset, setOffset] = useState<CropPoint>({ x: 0, y: 0 })
  const [error, setError] = useState('')
  const [saving, setSaving] = useState(false)

  const imgRef = useRef<HTMLImageElement>(null)
  const stageRef = useRef<HTMLDivElement>(null)
  const cropBoxRef = useRef<HTMLDivElement>(null)
  const pointersRef = useRef<Map<number, CropPoint>>(new Map())
  const pinchStartDistanceRef = useRef<number | null>(null)
  const pinchStartZoomRef = useRef(PROFILE_CROP_MIN_ZOOM)
  const latestRef = useRef({ zoom, offset, imageSize, cropSide })

  useEffect(() => {
    latestRef.current = { zoom, offset, imageSize, cropSide }
  }, [zoom, offset, imageSize, cropSide])

  useEffect(() => {
    const box = cropBoxRef.current
    if (!box) return
    const updateSize = () => {
      const next = Math.round(box.clientWidth)
      if (next > 0) {
        setCropSide(next)
        const current = latestRef.current
        if (current.imageSize) {
          const size = current.imageSize
          setOffset((prev) => clampCropOffset(prev, size, next, current.zoom))
        }
      }
    }
    updateSize()
    if (typeof ResizeObserver === 'undefined') return
    const observer = new ResizeObserver(updateSize)
    observer.observe(box)
    return () => observer.disconnect()
  }, [])

  const applyZoom = useCallback((nextZoom: number) => {
    const clamped = Math.min(PROFILE_CROP_MAX_ZOOM, Math.max(PROFILE_CROP_MIN_ZOOM, nextZoom))
    const current = latestRef.current
    if (current.imageSize) {
      const size = current.imageSize
      setOffset((prev) =>
        scaleOffsetForZoom(prev, current.zoom, clamped, size, current.cropSide),
      )
    }
    setZoom(clamped)
  }, [])

  useEffect(() => {
    const stage = stageRef.current
    if (!stage) return
    const onWheel = (event: WheelEvent) => {
      if (!latestRef.current.imageSize) return
      event.preventDefault()
      const delta = -event.deltaY * 0.0025
      applyZoom(latestRef.current.zoom + delta)
    }
    stage.addEventListener('wheel', onWheel, { passive: false })
    return () => stage.removeEventListener('wheel', onWheel)
  }, [applyZoom])

  const handlePointerDown = (event: ReactPointerEvent<HTMLDivElement>) => {
    event.stopPropagation()
    if (!imageSize || saving || busy) return
    event.currentTarget.setPointerCapture(event.pointerId)
    pointersRef.current.set(event.pointerId, { x: event.clientX, y: event.clientY })
    if (pointersRef.current.size === 2) {
      const [p1, p2] = Array.from(pointersRef.current.values())
      pinchStartDistanceRef.current = pointerDistance(p1, p2)
      pinchStartZoomRef.current = zoom
    }
  }

  const handlePointerMove = (event: ReactPointerEvent<HTMLDivElement>) => {
    event.stopPropagation()
    if (!imageSize || !pointersRef.current.has(event.pointerId)) return
    const prevPoint = pointersRef.current.get(event.pointerId)!
    const nextPoint = { x: event.clientX, y: event.clientY }
    pointersRef.current.set(event.pointerId, nextPoint)

    if (pointersRef.current.size === 1) {
      const dx = nextPoint.x - prevPoint.x
      const dy = nextPoint.y - prevPoint.y
      setOffset((prev) =>
        clampCropOffset({ x: prev.x + dx, y: prev.y + dy }, imageSize, cropSide, zoom),
      )
    } else if (pointersRef.current.size === 2 && pinchStartDistanceRef.current) {
      const [p1, p2] = Array.from(pointersRef.current.values())
      const dist = pointerDistance(p1, p2)
      if (dist > 0) {
        applyZoom(pinchStartZoomRef.current * (dist / pinchStartDistanceRef.current))
      }
    }
  }

  const handlePointerEnd = (event: ReactPointerEvent<HTMLDivElement>) => {
    event.stopPropagation()
    pointersRef.current.delete(event.pointerId)
    if (pointersRef.current.size < 2) {
      pinchStartDistanceRef.current = null
    }
  }

  const handleConfirm = async () => {
    const img = imgRef.current
    if (!img || !imageSize || saving || busy) return
    setSaving(true)
    setError('')
    try {
      const rect = computeCropSourceRect(imageSize, cropSide, zoom, offset)
      const canvas = document.createElement('canvas')
      canvas.width = rect.outputSize
      canvas.height = rect.outputSize
      const ctx = canvas.getContext('2d')
      if (!ctx) throw new Error('Could not prepare photo crop.')
      ctx.fillStyle = '#ffffff'
      ctx.fillRect(0, 0, rect.outputSize, rect.outputSize)
      ctx.drawImage(
        img,
        rect.x,
        rect.y,
        rect.size,
        rect.size,
        0,
        0,
        rect.outputSize,
        rect.outputSize,
      )
      const blob = await new Promise<Blob>((resolve, reject) => {
        canvas.toBlob(
          (result) => (result ? resolve(result) : reject(new Error('Could not export cropped photo.'))),
          'image/jpeg',
          0.85,
        )
      })
      onConfirm(blob)
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Could not crop photo.')
      setSaving(false)
    }
  }

  const totalScale = imageSize ? computeBaseScale(imageSize, cropSide) * zoom : 1
  const isAdjusted = zoom > 1.001 || Math.abs(offset.x) > 0.5 || Math.abs(offset.y) > 0.5
  const disabled = !imageSize || saving || busy

  return (
    <div className="grid gap-4">
      <div
        ref={stageRef}
        onPointerDown={handlePointerDown}
        onPointerMove={handlePointerMove}
        onPointerUp={handlePointerEnd}
        onPointerCancel={handlePointerEnd}
        className="relative mx-auto aspect-square w-full max-w-[300px] cursor-grab overflow-hidden rounded-2xl bg-black/90 select-none touch-none active:cursor-grabbing"
        aria-label="Profile photo crop area"
      >
        <img
          ref={imgRef}
          src={photoUrl}
          alt="Crop preview"
          draggable={false}
          onLoad={(event) => {
            const { naturalWidth, naturalHeight } = event.currentTarget
            if (naturalWidth > 0 && naturalHeight > 0) {
              setImageSize({ width: naturalWidth, height: naturalHeight })
            } else {
              setError('Could not read that photo.')
            }
          }}
          onError={() => setError('Could not load that photo.')}
          className="pointer-events-none absolute top-1/2 left-1/2 max-w-none select-none"
          style={
            imageSize
              ? {
                  width: `${imageSize.width * totalScale}px`,
                  height: `${imageSize.height * totalScale}px`,
                  transform: `translate(calc(-50% + ${offset.x}px), calc(-50% + ${offset.y}px))`,
                }
              : { opacity: 0 }
          }
        />

        {/* Circular cutout guide matching rounded avatars */}
        <div
          ref={cropBoxRef}
          className="pointer-events-none absolute inset-4 rounded-full border-2 border-white/85 shadow-[0_0_0_9999px_rgba(0,0,0,0.58)]"
        />
      </div>

      {/* Zoom slider */}
      <div className="flex items-center gap-2.5 px-1">
        <button
          type="button"
          disabled={disabled || zoom <= PROFILE_CROP_MIN_ZOOM}
          onClick={() => applyZoom(zoom - 0.25)}
          aria-label="Zoom out"
          className="flex size-8 shrink-0 items-center justify-center rounded-full border border-border bg-card text-foreground transition hover:bg-muted disabled:opacity-40"
        >
          <ZoomOut className="size-4" />
        </button>
        <input
          type="range"
          aria-label="Zoom"
          min={PROFILE_CROP_MIN_ZOOM}
          max={PROFILE_CROP_MAX_ZOOM}
          step={0.01}
          disabled={disabled}
          value={zoom}
          onChange={(event) => applyZoom(Number(event.target.value))}
          className="h-1.5 w-full cursor-pointer accent-primary disabled:opacity-40"
        />
        <button
          type="button"
          disabled={disabled || zoom >= PROFILE_CROP_MAX_ZOOM}
          onClick={() => applyZoom(zoom + 0.25)}
          aria-label="Zoom in"
          className="flex size-8 shrink-0 items-center justify-center rounded-full border border-border bg-card text-foreground transition hover:bg-muted disabled:opacity-40"
        >
          <ZoomIn className="size-4" />
        </button>
        <button
          type="button"
          disabled={disabled || !isAdjusted}
          onClick={() => {
            setZoom(PROFILE_CROP_MIN_ZOOM)
            setOffset({ x: 0, y: 0 })
          }}
          aria-label="Reset crop"
          className="flex size-8 shrink-0 items-center justify-center rounded-full border border-border bg-card text-foreground transition hover:bg-muted disabled:opacity-40"
        >
          <RotateCcw className="size-3.5" />
        </button>
      </div>

      {error && (
        <p role="alert" className="rounded-xl border border-destructive/20 bg-destructive/10 px-3 py-2 text-center text-xs font-medium text-destructive">
          {error}
        </p>
      )}

      <div className="flex items-center justify-end gap-2 pt-1">
        <button
          type="button"
          disabled={saving || busy}
          onClick={onCancel}
          className="rounded-full border border-border px-4 py-2 text-xs font-semibold text-muted-foreground transition hover:bg-muted disabled:opacity-50"
        >
          Cancel
        </button>
        <button
          type="button"
          disabled={disabled || Boolean(error)}
          onClick={() => void handleConfirm()}
          className="rounded-full bg-primary px-5 py-2 text-xs font-semibold text-primary-foreground shadow-xs transition hover:opacity-90 disabled:opacity-50"
        >
          {saving || busy ? 'Saving…' : 'Save photo'}
        </button>
      </div>
    </div>
  )
}

export function ProfilePhotoCropSheet({
  photo,
  busy = false,
  onCancel,
  onConfirm,
}: {
  photo: PendingCropPhoto | null
  busy?: boolean
  onCancel: () => void
  onConfirm: (blob: Blob) => void
}) {
  return (
    <SettingsModal
      open={photo !== null}
      onClose={() => {
        if (!busy) onCancel()
      }}
      title="Crop profile photo"
      description="Drag to position and zoom to frame your photo."
      maxWidth="max-w-md"
    >
      {photo && (
        <ProfilePhotoCropBody
          key={photo.url}
          photoUrl={photo.url}
          busy={busy}
          onCancel={onCancel}
          onConfirm={onConfirm}
        />
      )}
    </SettingsModal>
  )
}
