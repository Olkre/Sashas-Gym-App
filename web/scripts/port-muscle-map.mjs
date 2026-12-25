import fs from 'node:fs'

const source = fs.readFileSync(new URL('../../ios-legacy/SashasGymShared/MuscleMapSVGRegistry.swift', import.meta.url), 'utf8')
const strings = (block) => [...block.matchAll(/"([^"]*)"/g)].map((match) => match[1])
const headBlock = source.match(/static let heads: \[Path\] = \[(.*?)\n    \]/s)?.[1] ?? ''
const rawBlock = source.match(/private static let rawMusclePaths: \[Int: \[String\]\] = \[(.*?)\n    \]\s*\n/s)?.[1] ?? ''
const heads = strings(headBlock)
const paths = {}
for (const match of rawBlock.matchAll(/(\d+): \[\s*\/\/[^\n]*\n(.*?)(?=\n        \],?\s*\n|\n    \])/gs)) {
  paths[match[1]] = strings(match[2])
}
const finalEntry = rawBlock.match(/17: \[\s*\/\/[^\n]*\n([\s\S]*)$/)
if (finalEntry) paths['17'] = strings(finalEntry[1])

const output = `// Ported from ios-legacy/SashasGymShared/MuscleMapSVGRegistry.swift.\nexport const expoMuscleMap = ${JSON.stringify({ viewBox: '0 0 533 578', heads, paths }, null, 2)} as const\n`
fs.writeFileSync(new URL('../src/expoMuscleMap.ts', import.meta.url), output)
console.log(`ported ${heads.length} heads and ${Object.keys(paths).length} muscle groups`)
