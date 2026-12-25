import { defineConfig } from 'vitest/config'
export default defineConfig({ test: { include: ['scripts/regression/set-reorder.test.ts'], environment: 'node', testTimeout: 30000 } })
