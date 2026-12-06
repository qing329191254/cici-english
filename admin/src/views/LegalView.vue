<template>
  <el-card v-loading="loading">
    <template #header>
      <div class="header">
        <span>协议管理</span>
        <el-link
          v-if="current"
          type="primary"
          :href="publicUrl"
          target="_blank"
          :underline="false"
        >
          打开公开页
        </el-link>
      </div>
    </template>

    <el-tabs v-model="activeSlug" @tab-change="onTabChange">
      <el-tab-pane label="用户协议" name="user-agreement" />
      <el-tab-pane label="隐私政策" name="privacy-policy" />
    </el-tabs>

    <el-form label-position="top" class="form">
      <el-form-item label="标题">
        <el-input v-model="title" maxlength="80" show-word-limit />
      </el-form-item>
      <el-form-item label="更新日期">
        <el-input v-model="updatedAt" placeholder="例如 2026-12-01" style="max-width: 220px" />
      </el-form-item>
      <el-form-item label="正文">
        <el-input
          v-model="body"
          type="textarea"
          :rows="18"
          placeholder="支持简易 Markdown：## 小标题、- 列表项，空行分段"
        />
      </el-form-item>
      <el-form-item>
        <el-button type="primary" :loading="saving" @click="onSave">保存并发布</el-button>
        <el-button :disabled="loading || saving" @click="reload">重新加载</el-button>
      </el-form-item>
      <p class="hint">
        保存后会覆盖公开页
        <code>{{ publicPath }}</code>
        ，App 登录页与设置页将打开该链接。
      </p>
    </el-form>
  </el-card>
</template>

<script setup lang="ts">
import { computed, onMounted, ref } from 'vue'
import { ElMessage } from 'element-plus'
import { getLegalDoc, saveLegalDoc } from '../api/legal'
import { useAuthStore } from '../stores/auth'

const auth = useAuthStore()
const loading = ref(false)
const saving = ref(false)
const activeSlug = ref('user-agreement')
const title = ref('')
const updatedAt = ref('')
const body = ref('')
const publicPath = ref('/legal/user-agreement.html')

const current = computed(() => Boolean(title.value || body.value))
const publicUrl = computed(() => publicPath.value)

async function load(slug: string) {
  if (!auth.state.token) return
  loading.value = true
  try {
    const doc = await getLegalDoc(auth.state.token, slug)
    title.value = doc.title
    updatedAt.value = doc.updatedAt
    body.value = doc.body
    publicPath.value = doc.publicPath
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '加载协议失败')
  } finally {
    loading.value = false
  }
}

async function reload() {
  await load(activeSlug.value)
}

async function onTabChange(name: string | number) {
  await load(String(name))
}

async function onSave() {
  if (!auth.state.token) return
  if (!title.value.trim() || !updatedAt.value.trim() || !body.value.trim()) {
    ElMessage.warning('请填写标题、日期和正文')
    return
  }
  saving.value = true
  try {
    const doc = await saveLegalDoc(auth.state.token, activeSlug.value, {
      title: title.value,
      updatedAt: updatedAt.value,
      body: body.value,
    })
    title.value = doc.title
    updatedAt.value = doc.updatedAt
    body.value = doc.body
    publicPath.value = doc.publicPath
    ElMessage.success('已保存并发布到公开页')
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '保存失败')
  } finally {
    saving.value = false
  }
}

onMounted(() => {
  void load(activeSlug.value)
})
</script>

<style scoped>
.header {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 12px;
}
.form {
  max-width: 920px;
}
.hint {
  margin: 0;
  color: #909399;
  font-size: 13px;
  line-height: 1.5;
}
code {
  font-size: 12px;
}
</style>
