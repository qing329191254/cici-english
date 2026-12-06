import { defineConfig } from 'vite'
import vue from '@vitejs/plugin-vue'

// 生产挂在 /admin/；本地开发仍用根路径
export default defineConfig(({ mode }) => ({
  base: mode === 'production' ? '/admin/' : '/',
  plugins: [vue()],
  server: {
    port: 5173,
    proxy: {
      '/api': {
        target: 'http://127.0.0.1:8000',
        changeOrigin: true,
      },
    },
  },
}))
