import { defineConfig } from 'vitest/config'
export default defineConfig({ test: { include: ['scripts/regression/next-exercise.test.ts'], environment: 'node', testTimeout: 30000 } })
