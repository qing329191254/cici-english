<template>
  <div class="login-page">
    <div class="backdrop" aria-hidden="true">
      <img class="photo" :src="heroUrl" alt="" />
      <div class="veil"></div>
    </div>

    <div class="panel">
      <div class="brand">
        <img class="brand-mark" :src="logoUrl" alt="Cici" />
        <div>
          <div class="name">Cici English</div>
          <div class="sub">运营后台</div>
        </div>
      </div>
      <el-form class="form" @submit.prevent="onSubmit">
        <el-form-item>
          <el-input
            v-model="username"
            placeholder="管理员账号"
            size="large"
            clearable
            autocomplete="username"
          />
        </el-form-item>
        <el-form-item>
          <el-input
            v-model="password"
            type="password"
            placeholder="密码"
            size="large"
            show-password
            autocomplete="current-password"
            @keyup.enter="onSubmit"
          />
        </el-form-item>
        <el-button
          type="primary"
          size="large"
          class="submit"
          :loading="loading"
          native-type="submit"
          @click="onSubmit"
        >
          登录
        </el-button>
      </el-form>
    </div>
  </div>
</template>

<script setup lang="ts">
import { ref } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { ElMessage } from 'element-plus'
import { ApiError } from '../api/client'
import { useAuthStore } from '../stores/auth'

const auth = useAuthStore()
const router = useRouter()
const route = useRoute()
const heroUrl = `${import.meta.env.BASE_URL}admin-hero-atmosphere.jpg`
const logoUrl = `${import.meta.env.BASE_URL}app-icon.png`

const username = ref('')
const password = ref('')
const loading = ref(false)

async function onSubmit() {
  if (!username.value.trim() || !password.value) {
    ElMessage.warning('请输入账号和密码')
    return
  }
  loading.value = true
  try {
    await auth.login(username.value, password.value)
    ElMessage.success('登录成功')
    const redirect = typeof route.query.redirect === 'string' ? route.query.redirect : '/'
    await router.replace(redirect || '/')
  } catch (e) {
    const msg =
      e instanceof ApiError
        ? e.message
        : e instanceof Error
          ? e.message
          : '登录失败'
    ElMessage.error(msg)
  } finally {
    loading.value = false
  }
}
</script>

<style scoped>
.login-page {
  position: relative;
  min-height: 100vh;
  display: flex;
  align-items: center;
  justify-content: center;
  padding: 24px;
  overflow: hidden;
}
.backdrop {
  position: absolute;
  inset: 0;
  z-index: 0;
}
.photo {
  width: 100%;
  height: 100%;
  object-fit: cover;
  filter: saturate(0.9) contrast(1.05);
  transform: scale(1.04);
}
.veil {
  position: absolute;
  inset: 0;
  background:
    linear-gradient(120deg, rgba(247, 241, 232, 0.9), rgba(247, 241, 232, 0.55) 45%, rgba(238, 244, 251, 0.78)),
    radial-gradient(ellipse at 70% 30%, rgba(255, 255, 255, 0.35), transparent 55%);
}
.panel {
  position: relative;
  z-index: 1;
  width: 100%;
  max-width: 400px;
  background: rgba(255, 255, 255, 0.78);
  backdrop-filter: blur(18px) saturate(1.1);
  -webkit-backdrop-filter: blur(18px) saturate(1.1);
  border: 1px solid rgba(255, 255, 255, 0.7);
  border-radius: 18px;
  padding: 36px 32px 32px;
  box-shadow: 0 24px 60px rgba(40, 30, 10, 0.12);
}
.brand {
  display: flex;
  align-items: center;
  gap: 12px;
  margin-bottom: 28px;
}
.brand-mark {
  width: 48px;
  height: 48px;
  border-radius: 14px;
  object-fit: cover;
  flex-shrink: 0;
}
.name {
  font-size: 20px;
  font-weight: 600;
  letter-spacing: -0.02em;
  color: var(--cici-ink);
}
.sub {
  margin-top: 2px;
  color: var(--cici-muted);
  font-size: 13px;
}
.form :deep(.el-form-item) {
  margin-bottom: 16px;
}
.submit {
  width: 100%;
  margin-top: 8px;
}
</style>
