import { bodySvgPaths } from '../../bodySvgPaths'

export type BodyAnatomy = 'male' | 'female'

const femaleRegionIds: Partial<Record<number, number>> = { 2: 1, 4: 5 }
const svgNamespace = 'http://www.w3.org/2000/svg'
const cache = new Map<BodyAnatomy, (ids: number[]) => string>()

export function muscleThumbnails(anatomy: BodyAnatomy) {
  const cached = cache.get(anatomy)
  if (cached) return cached

  const figure = bodySvgPaths[anatomy]
  const [left, , width] = figure.contentViewBox.split(' ').map(Number)
  const middle = left + width / 2
  const regionPaths: Readonly<Record<string, readonly string[]>> = figure.paths
  const paths = [
    ...figure.static.map(d => ({ id: 0, d })),
    ...Object.entries(regionPaths).flatMap(([id, paths]) => paths.map(d => ({ id: Number(id), d }))),
  ]
  const svg = document.createElementNS(svgNamespace, 'svg')
  svg.setAttribute('aria-hidden', 'true')
  svg.style.cssText = 'position:absolute;width:0;height:0;visibility:hidden'
  const elements = paths.map(({ d }) => {
    const path = document.createElementNS(svgNamespace, 'path')
    path.setAttribute('d', d)
    svg.append(path)
    return path
  })
  document.body.append(svg)
  const geometry = paths.map((path, index) => {
    const { x, y, width, height } = elements[index].getBBox()
    return { ...path, bounds: { x, y, width, height, right: x + width, bottom: y + height } }
  })
  svg.remove()
  const sides = { front: [] as typeof geometry, back: [] as typeof geometry }
  for (const path of geometry) {
    const side = path.bounds.x + path.bounds.width / 2 < middle ? 'front' : 'back'
    sides[side].push(path)
  }

  const thumbnails = new Map<string, string>()
  function thumbnail(ids: number[]) {
    const key = ids.join(',')
    const cached = thumbnails.get(key)
    if (cached) return cached
    // The female illustration shares the chest and shoulder shapes.
    const activeIds = new Set(ids.map(id => anatomy === 'female' ? femaleRegionIds[id] ?? id : id))
    const highlighted = (path: typeof geometry[number]) => activeIds.has(path.id)
    const front = sides.front.filter(highlighted)
    const back = sides.back.filter(highlighted)
    const regionCount = (paths: typeof geometry) => new Set(paths.map(path => path.id)).size
    const area = (paths: typeof geometry) => paths.reduce((sum, { bounds }) => sum + bounds.width * bounds.height, 0)
    const useBack = regionCount(back) > regionCount(front) || (
      regionCount(back) === regionCount(front) && area(back) > area(front)
    )
    const active = useBack ? back : front
    if (!active.length) return ''

    const minX = Math.min(...active.map(({ bounds }) => bounds.x))
    const minY = Math.min(...active.map(({ bounds }) => bounds.y))
    const maxX = Math.max(...active.map(({ bounds }) => bounds.right))
    const maxY = Math.max(...active.map(({ bounds }) => bounds.bottom))
    // Retain some neighboring anatomy so the highlighted shapes read as part of the body.
    const size = Math.max(140, maxX - minX + 44, maxY - minY + 44)
    const x = (minX + maxX - size) / 2
    const y = (minY + maxY - size) / 2
    const art = (useBack ? sides.back : sides.front)
      .filter(({ bounds }) => bounds.right > x && bounds.x < x + size && bounds.bottom > y && bounds.y < y + size)
      .map(path => `<path d="${path.d}" fill="${highlighted(path) ? '#7ac52c' : '#8c969e'}" fill-rule="evenodd"/>`)
      .join('')
    const source = `<svg xmlns="${svgNamespace}" viewBox="${x} ${y} ${size} ${size}">${art}</svg>`
    const url = `data:image/svg+xml,${encodeURIComponent(source)}`
    thumbnails.set(key, url)
    return url
  }

  cache.set(anatomy, thumbnail)
  return thumbnail
}
