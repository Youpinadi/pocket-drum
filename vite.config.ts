import react from '@vitejs/plugin-react'
import { defineConfig } from 'vitest/config'

export default defineConfig(({ command }) => ({
  // Served from https://<user>.github.io/drum-beats/ on GitHub Pages.
  base: command === 'build' ? '/pocket-drum/' : '/',
  plugins: [react()],
  server: {
    port: 3000,
    open: true,
  },
  test: {
    environment: 'node',
  },
}))
