import { defineConfig } from 'vitest/config';

export default defineConfig({
  test: {
    // The default worker pool fails to start on some Windows/Node setups
    // ("Cannot read properties of undefined (reading 'config')").
    pool: 'vmThreads',
  },
});
