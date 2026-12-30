<template>
  <el-container class="layout">
    <el-aside width="220px" class="aside">
      <div class="brand">
        <img class="brand-mark" :src="logoUrl" alt="Cici" />
        <span>Cici English</span>
      </div>
      <el-menu
        :default-active="route.path"
        :default-openeds="menuOpeneds"
        router
      >
        <el-menu-item index="/dashboard">
          <el-icon><Odometer /></el-icon>
          <span>概览</span>
        </el-menu-item>
        <el-menu-item index="/books">
          <el-icon><Reading /></el-icon>
          <span>教材词库</span>
        </el-menu-item>
        <el-menu-item index="/homework-settings">
          <el-icon><EditPen /></el-icon>
          <span>作业设置</span>
        </el-menu-item>
        <el-menu-item index="/users">
          <el-icon><User /></el-icon>
          <span>账号管理</span>
        </el-menu-item>
        <el-menu-item index="/mall">
          <el-icon><Goods /></el-icon>
          <span>积分商城</span>
        </el-menu-item>
        <el-menu-item index="/feedback">
          <el-icon><ChatLineSquare /></el-icon>
          <span>意见反馈</span>
        </el-menu-item>
        <el-menu-item index="/practice">
          <el-icon><ChatDotRound /></el-icon>
          <span>AI 对话</span>
        </el-menu-item>
        <el-menu-item index="/games">
          <el-icon><Trophy /></el-icon>
          <span>游戏</span>
        </el-menu-item>
        <el-menu-item index="/legal">
          <el-icon><Document /></el-icon>
          <span>协议管理</span>
        </el-menu-item>
        <el-sub-menu index="app-releases">
          <template #title>
            <el-icon><Upload /></el-icon>
            <span>App 更新</span>
          </template>
          <el-menu-item index="/app-releases/android">安卓更新</el-menu-item>
          <el-menu-item index="/app-releases/ios">iOS 更新</el-menu-item>
        </el-sub-menu>
      </el-menu>
    </el-aside>
    <el-container class="main-wrap">
      <el-header class="header" height="64px">
        <span class="title">{{ title }}</span>
        <div class="header-right">
          <span class="user">{{ displayName }}</span>
          <el-button link @click="onLogout">退出登录</el-button>
        </div>
      </el-header>
      <el-main class="main">
        <router-view />
      </el-main>
    </el-container>
  </el-container>
</template>

<script setup lang="ts">
import { computed } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { ElMessage, ElMessageBox } from 'element-plus'
import {
  ChatDotRound,
  ChatLineSquare,
  Document,
  EditPen,
  Goods,
  Odometer,
  Reading,
  Trophy,
  Upload,
  User,
} from '@element-plus/icons-vue'
import { useAuthStore } from '../stores/auth'

const route = useRoute()
const router = useRouter()
const auth = useAuthStore()
const logoUrl = `${import.meta.env.BASE_URL}app-icon.png`

const title = computed(() => (route.meta.title as string) || '后台')
const displayName = computed(
  () => auth.state.nickname || auth.state.username || '管理员',
)
const menuOpeneds = computed(() =>
  route.path.startsWith('/app-releases') ? ['app-releases'] : [],
)

async function onLogout() {
  try {
    await ElMessageBox.confirm('确定退出登录吗？', '提示', {
      confirmButtonText: '退出',
      cancelButtonText: '取消',
      type: 'warning',
    })
  } catch {
    return
  }
  auth.logout()
  ElMessage.success('已退出登录')
  await router.replace('/login')
}
</script>

<style scoped>
.layout {
  min-height: 100vh;
  background: var(--cici-bg);
}
.aside {
  border-right: 1px solid var(--cici-line);
  background: rgba(248, 250, 255, 0.72);
  backdrop-filter: blur(10px);
  -webkit-backdrop-filter: blur(10px);
  padding-top: 8px;
}
.brand {
  height: 64px;
  display: flex;
  align-items: center;
  gap: 10px;
  padding: 0 20px;
  font-weight: 600;
  font-size: 15px;
  letter-spacing: -0.02em;
  color: var(--cici-ink);
}
.brand-mark {
  width: 34px;
  height: 34px;
  border-radius: 10px;
  object-fit: cover;
  flex-shrink: 0;
}
.main-wrap {
  min-width: 0;
}
.header {
  display: flex;
  align-items: center;
  justify-content: space-between;
  border-bottom: 1px solid var(--cici-line);
  background: transparent;
  padding: 0 28px;
}
.title {
  font-size: 15px;
  font-weight: 600;
  letter-spacing: -0.02em;
}
.header-right {
  display: flex;
  align-items: center;
  gap: 4px;
}
.user {
  color: var(--cici-muted);
  font-size: 13px;
  margin-right: 4px;
}
.main {
  padding: 24px 28px 40px;
}
</style>
