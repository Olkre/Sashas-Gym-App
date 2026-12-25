import { defineConfig } from 'vitest/config'
export default defineConfig({ test: { include: ['ios-legacy/scripts/shared-coach.test.ts'], environment: 'node', testTimeout: 30000 } })
