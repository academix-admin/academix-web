import { fileURLToPath } from 'node:url';
import { defineConfig } from 'vitest/config';

// Unit tests for view-model logic (rules, services, hooks): `npm test`. Pages are proven by
// Playwright (e2e/) and screenshots; these prove the rules without a browser. ACADEMIX_PLAN 5.5.
export default defineConfig({
  resolve: { alias: { '@': fileURLToPath(new URL('./src', import.meta.url)) } },
  test: { include: ['src/**/*.test.ts', 'src/**/*.test.tsx', 'scripts/release/*.test.mjs'], environment: 'node' },
});
