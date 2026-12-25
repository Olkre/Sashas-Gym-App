import { defineConfig } from 'vitest/config'
export default defineConfig({ test: { include: ['ios-legacy/scripts/next-exercise.test.ts'], environment: 'node', testTimeout: 30000 } })
