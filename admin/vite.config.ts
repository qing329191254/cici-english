import { defineConfig } from 'vite'
import vue from '@vitejs/plugin-vue'
import Components from 'unplugin-vue-components/vite'
import { ElementPlusResolver } from 'unplugin-vue-components/resolvers'

// 生产挂在 /admin/；本地开发仍用根路径
export default defineConfig(({ mode }) => ({
  base: mode === 'production' ? '/admin/' : '/',
  plugins: [
    vue(),
    // 模板里用到哪个 el- 组件才打包哪个；样式仍在 main.ts 整份引入，保证 style.css 的覆盖顺序
    Components({
      dts: false,
      dirs: [],
      resolvers: [ElementPlusResolver({ importStyle: false })],
    }),
  ],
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
