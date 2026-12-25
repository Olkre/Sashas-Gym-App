// The Start session flourish, after Fast Gym's StartSessionWave
// (ios/FastGym/StartSessionWave.swift + .metal). A wide wall of fire rises
// from the Start bar and burns Home away; the workout opens underneath, and
// the fire holds along the top while the streak rides up in it: a sticker of
// the count filled with live fire that burns the old count away to show the
// new one when this is the day's first workout. Tap it, or Dismiss, to end
// it sooner. Drawn with WebGL2 in overlays of its own, so it outlives the
// route change; skipped with Reduce Motion or without WebGL2.

import './start-session-flourish.css'

type Streak = { from: number; to: number }

export type StartFlourish = {
  /** Capture Home and mount the workout underneath it. */
  open: (navigate: () => Promise<void>) => void
  /** Starting failed: the fire goes out and Home comes back. */
  cancel: () => void
}

const VERTEX = `#version 300 es
out vec2 vUv;
void main() {
  vec2 p = vec2(float((gl_VertexID << 1) & 2), float(gl_VertexID & 2));
  gl_Position = vec4(p * 2.0 - 1.0, 0.0, 1.0);
  // Top-left origin, like the page and the stencils' rows.
  vUv = vec2(p.x, 1.0 - p.y);
}`

const NOISE = `
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float valueNoise(vec2 p) {
  vec2 i = floor(p), f = fract(p);
  vec2 w = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash(i), hash(i + vec2(1, 0)), w.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), w.x), w.y);
}
// Tall tongues that rise and lick sideways over time.
float flames(vec2 p, float time) {
  vec2 q = vec2(p.x / 34.0, p.y / 78.0 + time * 1.9);
  q.x += sin(q.y * 1.7 + time * 2.3) * 0.35;
  float n = valueNoise(q) * 0.55;
  n += valueNoise(q * 2.1 + vec2(5.2, time * 1.3)) * 0.3;
  n += valueNoise(q * 4.3 + vec2(1.7, time * 2.6)) * 0.15;
  return n;
}`

const WAVE = `#version 300 es
precision highp float;
in vec2 vUv;
out vec4 outColor;
uniform vec2 uSize;     // CSS pixels
uniform float uTime;
uniform vec4 uDome;     // centre x, top of the rim, radius x, radius y
uniform float uTrail;   // ember trail behind the rim
${NOISE}
vec4 waveColor(float s) {
  float stops[9] = float[9](-0.9, 0.0, 0.25, 0.45, 0.62, 0.74, 0.84, 0.93, 1.02);
  vec4 colors[9] = vec4[9](
    vec4(0.35, 0.05, 0.02, 0.00), vec4(0.35, 0.05, 0.02, 0.00), vec4(0.60, 0.08, 0.03, 0.22),
    vec4(0.88, 0.18, 0.04, 0.58), vec4(1.00, 0.36, 0.06, 0.82), vec4(1.00, 0.58, 0.12, 0.92),
    vec4(1.00, 0.90, 0.52, 0.98), vec4(1.00, 0.70, 0.22, 0.72), vec4(1.00, 0.45, 0.08, 0.00));
  if (s <= stops[0] || s >= stops[8]) return vec4(0);
  for (int i = 0; i < 8; i++) {
    if (s <= stops[i + 1]) return mix(colors[i], colors[i + 1], smoothstep(stops[i], stops[i + 1], s));
  }
  return vec4(0);
}
void main() {
  vec2 p = vUv * uSize;
  float x = clamp((p.x - uDome.x) / uDome.z, -1.0, 1.0);
  float rimY = uDome.y + uDome.w * (1.0 - sqrt(1.0 - x * x));
  float n = flames(p, uTime);
  float distanceToCut = rimY - p.y;
  float edge = distanceToCut - (n - 0.5) * 28.0;
  float phase = 0.84 + edge / (edge > 0.0 ? 85.0 : uTrail / 0.84);
  vec4 tintHere = waveColor(phase);
  float tint = clamp(tintHere.a * (0.7 + 0.6 * n), 0.0, 1.0);
  // Keep the smooth snapshot cut inside the opaque core even as the flame tips flicker.
  tint = max(tint, 1.0 - smoothstep(1.0, 7.0, abs(distanceToCut)));
  vec3 fire = min(tintHere.rgb * (0.85 + 0.35 * n), 1.0);
  // Scorch only the Home side of the rim. The live workout shows through the embers.
  float scorch = (1.0 - smoothstep(0.0, 24.0, edge)) * step(0.0, edge) * 0.55;
  vec4 page = vec4(0.32, 0.10, 0.03, 1.0) * scorch;
  outColor = vec4(fire, 1.0) * tint + page * (1.0 - tint);
}`

const BADGE = `#version 300 es
precision highp float;
in vec2 vUv;
out vec4 outColor;
uniform vec2 uSize;
uniform float uTime;
uniform float uChange;   // old count 0 … new count 1
uniform vec4 uNumbers;   // where the count sits (0…1)
uniform vec2 uPhase;     // time since it began forming, since it began burning out (negative: not yet)
uniform sampler2D uBefore;
uniform sampler2D uAfter;
${NOISE}
vec3 glyph(vec2 q, float old, float young) {
  if (q.x < 0.0 || q.y < 0.0 || q.x > 1.0 || q.y > 1.0) return vec3(0);
  return max(texture(uBefore, q).rgb * old, texture(uAfter, q).rgb * young);
}
void main() {
  float age = uPhase.x;
  if (age < 0.0) { outColor = vec4(0); return; }
  vec2 size = uSize;
  vec2 p = vUv * size;
  float time = uTime;
  float n = flames(p * 1.5, time * 1.5);
  float n2 = flames(p * 0.8 + vec2(40.0, 0.0), time * 1.2);

  vec3 was = textureLod(uBefore, vUv, 3.5).rgb;
  vec3 now = textureLod(uAfter, vUv, 3.5).rgb;
  float changing = clamp(length(was - now) * 4.0, 0.0, 1.0);

  float change = uChange;
  float slotY = clamp((vUv.y - uNumbers.y) / (uNumbers.w - uNumbers.y), 0.0, 1.0);
  float key = valueNoise(p / 9.0) * 0.45 + valueNoise(p / 3.5) * 0.15 + (1.0 - slotY) * 0.5;
  float burnT = clamp((change - 0.1) / 0.45, 0.0, 1.0);
  float riseT = clamp((change - 0.3) / 0.7, 0.0, 1.0);
  float burning = burnT * burnT * (3.0 - 2.0 * burnT) * 1.2 - key;
  float rising = (1.0 - pow(1.0 - riseT, 3.0)) * 1.45 - key;
  float oldLeft = 1.0 - smoothstep(0.0, 0.03, burning);
  float newCome = smoothstep(-0.05, 0.3, rising);
  float old = mix(1.0, oldLeft, changing);
  float young = mix(1.0, newCome, changing);
  float flareUp = changing * smoothstep(0.0, 0.2, change) * (1.0 - smoothstep(0.45, 0.7, change));
  float charring = changing * smoothstep(-0.2, 0.0, burning) * oldLeft * (1.0 - newCome);
  float emberLine = changing * exp(-pow(burning / 0.04, 2.0)) * (1.0 - newCome);
  float whiteHot = changing * smoothstep(-0.05, 0.1, rising) * (1.0 - smoothstep(0.1, 0.7, rising));
  float ghost = changing * clamp(now.g * 2.5, 0.0, 1.0) * smoothstep(-0.35, -0.05, rising) * (1.0 - newCome);

  vec2 waver = vec2((n - 0.5) * 6.0, (n2 - 0.5) * 3.5) * (1.0 + flareUp * 0.8);
  vec3 body = glyph((p + waver) / size, old, young);
  float reach = 16.0 + (flareUp + whiteHot) * 26.0;
  float lift = pow(n2, 1.6) * reach;
  vec2 below = p + vec2((n - 0.5) * 8.0, lift);
  float licks = smoothstep(0.5 - flareUp * 0.2, 0.8, n) * (1.0 - lift / reach);
  vec3 tongue = glyph(below / size, old, young) * licks;
  vec3 still = glyph(p / size, old, young);
  vec3 shape = vec3(min(max(body.r, tongue.r), still.g), still.g, still.b);

  vec2 drift = vec2(sin(time * 1.3 + p.y * 0.05) * 6.0, -age * 12.0);
  float haze = textureLod(uBefore, (p + drift) / size, 4.5).g;
  float wisps = flames(p * 1.1 + vec2(0.0, 20.0), time * 0.9);
  float gather = smoothstep(0.0, 0.12, age);
  float formed = smoothstep(0.05, 0.55, age);
  float grain = flames(p * 2.6 + vec2(9.0, 3.0), time * 0.4);
  shape *= smoothstep(grain - 0.15, grain + 0.15, formed * 1.35);

  float streak = flames(vec2(p.x * 2.2, p.y * 0.9), time * 1.6);
  float heat = clamp(1.4 - vUv.y * 1.05 + (streak - 0.5) * 0.8 + flareUp * 0.35, 0.0, 1.0);
  vec3 fire = mix(vec3(0.82, 0.08, 0.03), vec3(1.0, 0.42, 0.05), smoothstep(0.1, 0.45, heat));
  fire = mix(fire, vec3(1.0, 0.84, 0.22), smoothstep(0.5, 0.85, heat));
  fire = mix(fire, vec3(1.0, 0.97, 0.85), clamp(whiteHot * 1.3, 0.0, 1.0));
  vec3 outline = mix(vec3(1.0, 0.98, 0.95), vec3(1.0, 0.85, 0.6), flareUp * 0.6);

  vec4 color = vec4(vec3(0.1, 0.03, 0.02), 1.0) * shape.b * 0.92;
  color = color * (1.0 - shape.g) + vec4(outline, 1.0) * shape.g;
  color = color * (1.0 - shape.r) + vec4(fire, 1.0) * shape.r;
  color.rgb = mix(color.rgb, vec3(0.14, 0.09, 0.07) * color.a, clamp(charring * 1.2, 0.0, 0.92));
  float ember = emberLine * clamp(shape.g * 2.0 + 0.3, 0.0, 1.0);
  color += vec4(vec3(1.0, 0.55, 0.12) * ember, ember) * (1.0 - color.a * 0.5);

  float smoke = clamp(haze * 2.5, 0.0, 1.0) * smoothstep(0.3, 0.75, wisps) * (1.0 - formed);
  float around = clamp(max(was.g, now.g) * 2.5, 0.0, 1.0);
  float burst = clamp((flareUp * 0.6 + emberLine * 1.4 + whiteHot * 0.6) * around + ghost * 0.9, 0.0, 1.0) * smoothstep(0.4, 0.8, n);
  float loose = clamp(max(smoke, burst), 0.0, 1.0);
  vec3 looseColor = mix(vec3(0.95, 0.25, 0.04), vec3(1.0, 0.7, 0.2), smoothstep(0.5, 0.9, wisps));
  color = color * (1.0 - loose) + vec4(looseColor, 1.0) * loose;
  color *= gather;

  float burnOut = uPhase.y;
  if (burnOut >= 0.0) {
    float t = burnOut / 0.8;
    float k = valueNoise(p / 15.0) * 0.5 + valueNoise(p / 5.0) * 0.2 + (1.0 - vUv.y) * 0.45;
    float since = t * 1.45 - k;
    float charred = smoothstep(-0.14, 0.0, since);
    color.rgb = mix(color.rgb, vec3(0.16, 0.11, 0.09) * color.a, charred * 0.9);
    float e = exp(-pow(since / 0.035, 2.0)) * color.a;
    float intact = 1.0 - smoothstep(0.0, 0.02, since);
    color *= intact;
    color += vec4(vec3(1.0, 0.5, 0.12) * e, e) * (1.0 - intact * 0.5);
  }
  outColor = color;
}`

function program(gl: WebGL2RenderingContext, fragment: string) {
  const compile = (type: number, source: string) => {
    const shader = gl.createShader(type)!
    gl.shaderSource(shader, source)
    gl.compileShader(shader)
    if (!gl.getShaderParameter(shader, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(shader) ?? 'shader')
    return shader
  }
  const result = gl.createProgram()!
  gl.attachShader(result, compile(gl.VERTEX_SHADER, VERTEX))
  gl.attachShader(result, compile(gl.FRAGMENT_SHADER, fragment))
  gl.linkProgram(result)
  if (!gl.getProgramParameter(result, gl.LINK_STATUS)) throw new Error(gl.getProgramInfoLog(result) ?? 'program')
  gl.useProgram(result)
  const uniforms = new Map<string, WebGLUniformLocation | null>()
  return (name: string) => {
    if (!uniforms.has(name)) uniforms.set(name, gl.getUniformLocation(result, name))
    return uniforms.get(name)!
  }
}

function overlayCanvas(className: string, zIndex: number) {
  const canvas = document.createElement('canvas')
  canvas.className = className
  canvas.setAttribute('aria-hidden', 'true')
  Object.assign(canvas.style, { position: 'fixed', pointerEvents: 'none', zIndex: String(zIndex) })
  return canvas
}

function context(canvas: HTMLCanvasElement) {
  return canvas.getContext('webgl2', { premultipliedAlpha: true, alpha: true, antialias: false })
}

const clamp01 = (t: number) => Math.min(1, Math.max(0, t))

// Fast Gym WaveTimeline: cubic-bezier(.32, 0, .2, 1).
function sweepProgress(x: number) {
  let t = x
  for (let i = 0; i < 5; i++) {
    const value = t * (0.96 + t * (-1.32 + 1.36 * t))
    t = clamp01(t - (value - x) / (0.96 - 2.64 * t + 4.08 * t * t))
  }
  return t * t * (3 - 2 * t)
}

const RISE = 1.4
const FORM = 0.55
const STAY = 3.75
const BURN_OUT = 0.95
const LEAVE = 0.6

export function beginStartFlourish(streak: Streak | null, preview = false): StartFlourish | null {
  if (window.matchMedia('(prefers-reduced-motion: reduce)').matches) return null
  if (preview) window.dispatchEvent(new Event('sgym:demo-step'))
  const canvas = overlayCanvas('sgym-start-fire', 2147483000)
  const gl = context(canvas)
  if (!gl) return null
  let uniform: ReturnType<typeof program>
  try { uniform = program(gl, WAVE) } catch { return null }

  // The preview is scaled down again on the 3D phone. Keep the soft fire at half
  // resolution and reserve the extra pixels for the small lettering canvas.
  const scale = preview ? 0.5 : Math.min(2, window.devicePixelRatio || 1)
  const width = window.innerWidth
  const height = window.innerHeight
  Object.assign(canvas.style, { inset: '0', width: '100vw', height: '100dvh' })
  canvas.width = Math.round(width * scale)
  canvas.height = Math.round(height * scale)
  document.body.appendChild(canvas)
  gl.viewport(0, 0, canvas.width, canvas.height)
  gl.enable(gl.BLEND)
  gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA)
  gl.uniform2f(uniform('uSize'), width, height)

  const radiusX = width * 1.35
  const radiusY = height * 0.34
  const startTop = height + 16
  const rimAbove = -radiusY * 0.08 - 18
  const sideDrop = radiusY * (1 - Math.sqrt(1 - (width / (2 * radiusX)) ** 2))
  const heldTrail = radiusY - rimAbove
  const root = document.documentElement
  let transition: ViewTransition | undefined
  let startedAt = 0
  let leavingAt: number | null = null
  let badge: StreakBadge | null = null
  let frame = 0
  let stopped = false

  const clearMask = () => {
    transition?.skipTransition()
    transition = undefined
    root.removeAttribute('data-start-sweep')
    root.style.removeProperty('--start-clip')
  }
  const finish = () => {
    if (stopped) return
    stopped = true
    if (transition) clearMask()
    window.removeEventListener('sgym:demo-step', interrupt)
    cancelAnimationFrame(frame)
    canvas.remove()
    gl.getExtension('WEBGL_lose_context')?.loseContext()
  }

  const interrupt = () => {
    badge?.dismiss()
    finish()
  }
  if (preview) window.addEventListener('sgym:demo-step', interrupt)

  const draw = (now: number) => {
    if (!startedAt) startedAt = now
    const t = (now - startedAt) / 1000
    const rise = sweepProgress(clamp01(t / RISE))
    const hasStreak = streak && streak.to > 0
    const end = rimAbove - 52
    let rimTop = Math.max(hasStreak ? rimAbove : end, startTop + (end - startTop) * rise)
    if (transition) {
      // Clip the outgoing page at the same ellipse as the shader's bright rim.
      const y = rimTop + sideDrop
      if (y < -14) clearMask()
      else root.style.setProperty('--start-clip', `path("M0 0 V${y} A${radiusX} ${radiusY} 0 0 1 ${width} ${y} V0 Z")`)
    }

    let trail = 52
    if (hasStreak && rimTop <= height * 0.55) {
      if (!badge && leavingAt === null) {
        badge = StreakBadge.present(streak, preview, () => { leavingAt ??= performance.now() })
      }
      trail += (heldTrail - trail) * clamp01((height * 0.55 - rimTop) / (height * 0.55 - rimAbove))
    }
    if (leavingAt !== null) {
      const out = clamp01((now - leavingAt) / (LEAVE * 1000))
      rimTop -= out * out * (heldTrail + radiusY + 120)
      if (out >= 1) return finish()
    }
    if (!hasStreak && t >= RISE) return finish()

    gl.clearColor(0, 0, 0, 0)
    gl.clear(gl.COLOR_BUFFER_BIT)
    gl.uniform1f(uniform('uTime'), t)
    gl.uniform4f(uniform('uDome'), width / 2, rimTop, radiusX, radiusY)
    gl.uniform1f(uniform('uTrail'), trail)
    // Clear the previous position, but shade only the rows within reach of the
    // scorch (24px), flame jitter (±14px) and trailing embers. GL starts at the bottom.
    const top = Math.max(0, Math.floor((rimTop - 40) * scale))
    const bottom = Math.min(canvas.height, Math.ceil((rimTop + sideDrop + trail + 16) * scale))
    if (bottom > top) {
      gl.enable(gl.SCISSOR_TEST)
      gl.scissor(0, canvas.height - bottom, canvas.width, bottom - top)
      gl.drawArrays(gl.TRIANGLES, 0, 3)
      gl.disable(gl.SCISSOR_TEST)
    }
    frame = requestAnimationFrame(draw)
  }

  return {
    open(navigate) {
      const start = () => {
        if (!stopped) frame = requestAnimationFrame(draw)
      }
      if (!document.startViewTransition) {
        void navigate().then(start, finish)
        return
      }
      root.setAttribute('data-start-sweep', '')
      transition = document.startViewTransition(() => stopped ? undefined : navigate())
      transition.ready.then(start, () => {
        if (!stopped) {
          clearMask()
          start()
        }
      })
    },
    cancel: interrupt,
  }
}

/** The fire-filled streak count that sits over the workout's top bar. */
class StreakBadge {
  private canvas: HTMLCanvasElement
  private button: HTMLButtonElement
  private frame = 0
  private formedAt = performance.now()
  private burnOutAt: number | null = null
  private done = false
  private timer: ReturnType<typeof setTimeout> | undefined

  static showing: StreakBadge | null = null

  static present(streak: Streak, preview: boolean, onFireOut: () => void) {
    StreakBadge.showing?.dismiss()
    try {
      const badge = new StreakBadge(streak, preview, onFireOut)
      StreakBadge.showing = badge
      return badge
    } catch {
      onFireOut()
      return null
    }
  }

  private constructor(streak: Streak, preview: boolean, private onFireOut: () => void) {
    const burns = streak.from !== streak.to
    const caption = preview || streak.to === 1 ? 'day streak' : 'days streak'
    // Canvas text can't read CSS variables, so take the app's rounded stack (Allo off Apple) from the root.
    const rounded = getComputedStyle(document.documentElement).getPropertyValue('--sgym-rounded-font').trim() || 'ui-rounded, system-ui, sans-serif'
    const numberFont = `900 104px ${rounded}`
    const captionFont = `900 34px ${rounded}`
    const measure = document.createElement('canvas').getContext('2d')!
    const textWidth = (text: string, font: string) => { measure.font = font; return measure.measureText(text).width }
    const numberSize = { w: Math.ceil(Math.max(textWidth(`${streak.from}`, numberFont), textWidth(`${streak.to}`, numberFont))), h: 124 }
    const captionSize = { w: textWidth(caption, captionFont), h: 41 }
    const overlap = 24
    const slant = 0.12
    const room = { top: 52, left: 30, bottom: 18, right: 30 }
    const blockHeight = numberSize.h + captionSize.h - overlap
    const blockWidth = Math.max(numberSize.w, captionSize.w) + blockHeight * slant
    const glyphs = { x: room.left, y: room.top, w: blockWidth, h: blockHeight }
    const canvasSize = { w: Math.ceil(glyphs.x + glyphs.w + room.right), h: Math.ceil(glyphs.y + glyphs.h + room.bottom) }
    const numberRect = { x: glyphs.x + glyphs.w / 2 - numberSize.w / 2, y: glyphs.y, w: numberSize.w, h: numberSize.h }
    const captionTop = numberRect.y + numberRect.h - overlap
    const scale = preview ? 1 : Math.min(2, window.devicePixelRatio || 1)

    // Stencils: red the fire-filled letters, green their outline, blue a dark drop.
    const stencil = (count: string) => {
      const image = document.createElement('canvas')
      image.width = Math.round(canvasSize.w * scale)
      image.height = Math.round(canvasSize.h * scale)
      const g = image.getContext('2d')!
      g.scale(scale, scale)
      g.lineJoin = 'round'
      g.textBaseline = 'top'
      g.textAlign = 'center'
      const cx = glyphs.x + glyphs.w / 2
      const cy = glyphs.y + glyphs.h / 2
      g.translate(cx, cy)
      g.transform(1, 0, -slant, 1, 0, 0)
      g.translate(-cx, -cy)
      const passes: [string, number, number][] = [['#0000ff', 7, 6], ['#00ffff', 7, 0], ['#ffffff', 0, 0]]
      for (const [color, outside, drop] of passes) {
        const text = (value: string, font: string, y: number) => {
          g.font = font
          g.fillStyle = color
          g.strokeStyle = color
          if (outside > 0) { g.lineWidth = outside * 2; g.strokeText(value, cx, y + drop) }
          g.fillText(value, cx, y + drop)
        }
        text(count, numberFont, numberRect.y + 6)
        text(caption, captionFont, captionTop)
      }
      return image
    }

    const canvas = overlayCanvas('sgym-streak-fire', 2147483001)
    const gl = context(canvas)
    if (!gl) throw new Error('webgl2')
    const uniform = program(gl, BADGE)
    canvas.width = Math.round(canvasSize.w * scale)
    canvas.height = Math.round(canvasSize.h * scale)
    const glyphMiddle = glyphs.y + glyphs.h / 2
    Object.assign(canvas.style, {
      width: `${canvasSize.w}px`, height: `${canvasSize.h}px`,
      left: `calc(50% - ${canvasSize.w / 2}px)`, top: `calc(var(--demo-safe-top, env(safe-area-inset-top, 0px)) + ${70 - glyphMiddle}px)`,
      pointerEvents: 'auto', cursor: 'pointer', touchAction: 'none',
    })
    canvas.setAttribute('role', 'img')
    canvas.removeAttribute('aria-hidden')
    canvas.setAttribute('aria-label', `${streak.to} ${caption}`)

    const texture = (unit: number, image: HTMLCanvasElement, name: string) => {
      const handle = gl.createTexture()
      gl.activeTexture(gl.TEXTURE0 + unit)
      gl.bindTexture(gl.TEXTURE_2D, handle)
      gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, image)
      gl.generateMipmap(gl.TEXTURE_2D)
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR)
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR)
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE)
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE)
      gl.uniform1i(uniform(name), unit)
    }
    const after = stencil(`${streak.to}`)
    texture(0, burns ? stencil(`${streak.from}`) : after, 'uBefore')
    texture(1, after, 'uAfter')
    gl.viewport(0, 0, canvas.width, canvas.height)
    gl.enable(gl.BLEND)
    gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA)
    gl.uniform2f(uniform('uSize'), canvasSize.w, canvasSize.h)
    gl.uniform4f(uniform('uNumbers'), numberRect.x / canvasSize.w, numberRect.y / canvasSize.h,
      (numberRect.x + numberRect.w) / canvasSize.w, (numberRect.y + numberRect.h) / canvasSize.h)

    // Dismiss, where the workout's corner button is, with a warm fill draining over the stay.
    const button = document.createElement('button')
    button.type = 'button'
    button.className = 'sgym-streak-dismiss'
    button.innerHTML = '<span class="sgym-streak-dismiss-fill"></span><span class="sgym-streak-dismiss-label">Dismiss</span>'
    button.addEventListener('click', () => this.burnOut())
    canvas.addEventListener('click', () => this.leave())

    document.body.append(canvas)
    if (!preview) document.body.append(button)
    if (preview) window.addEventListener('sgym:demo-step', this.stopPreview)
    this.canvas = canvas
    this.button = button

    const burnAt = burns ? FORM * 0.7 : null
    const draw = (now: number) => {
      if (this.done) return
      const age = (now - this.formedAt) / 1000
      const change = burnAt === null ? 1 : clamp01((age - burnAt) / 1.0)
      const burning = this.burnOutAt === null ? -1 : (now - this.burnOutAt) / 1000
      gl.clearColor(0, 0, 0, 0)
      gl.clear(gl.COLOR_BUFFER_BIT)
      gl.uniform1f(uniform('uTime'), age)
      gl.uniform1f(uniform('uChange'), change)
      gl.uniform2f(uniform('uPhase'), age, burning)
      gl.drawArrays(gl.TRIANGLES, 0, 3)
      if (burning >= BURN_OUT) return this.dismiss()
      this.frame = requestAnimationFrame(draw)
    }
    this.frame = requestAnimationFrame(draw)
    if (!preview) setTimeout(() => {
      if (this.done) return
      button.classList.add('is-settled')
      button.style.setProperty('--stay', `${STAY}s`)
    }, FORM * 1000)
    this.timer = setTimeout(() => this.burnOut(), (FORM + (preview ? 1.55 : STAY)) * 1000)
  }

  // The lettering can outlast the wave as it burns away.
  private stopPreview = () => this.dismiss()

  private fireOut() {
    const done = this.onFireOut
    this.onFireOut = () => {}
    done()
  }

  /** Its time is up (or Dismiss): the fire goes out and the letters burn away from the bottom. */
  burnOut() {
    if (this.done || this.burnOutAt !== null) return
    this.burnOutAt = performance.now()
    this.button.classList.remove('is-settled')
    this.button.disabled = true
    this.fireOut()
  }

  /** Tapped: it lifts away with the fire behind it. */
  leave() {
    if (this.done || this.burnOutAt !== null) return
    this.canvas.style.transition = 'transform .3s ease-out, opacity .3s ease-out'
    this.canvas.style.transform = 'translateY(-180px)'
    this.canvas.style.opacity = '0'
    this.button.classList.remove('is-settled')
    this.fireOut()
    setTimeout(() => this.dismiss(), 300)
  }

  dismiss() {
    if (this.done) return
    this.done = true
    window.removeEventListener('sgym:demo-step', this.stopPreview)
    clearTimeout(this.timer)
    cancelAnimationFrame(this.frame)
    this.canvas.remove()
    this.canvas.getContext('webgl2')?.getExtension('WEBGL_lose_context')?.loseContext()
    this.button.remove()
    if (StreakBadge.showing === this) StreakBadge.showing = null
    this.fireOut()
  }
}
