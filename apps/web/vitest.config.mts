import { defineConfig } from 'vitest/config';
import { fileURLToPath } from 'node:url';

export default defineConfig({
  // صفحات الخادم (tsx) في اختبارات القياس: JSX تلقائي، وtsconfig يتركه preserve لـ Next
  oxc: { jsx: { runtime: 'automatic' } },
  resolve: { alias: { '@': fileURLToPath(new URL('./', import.meta.url)) } },
  test: { include: ['**/*.test.ts'], exclude: ['node_modules', '.next', 'e2e/**'] },
});
