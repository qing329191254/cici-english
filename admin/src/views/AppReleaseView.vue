<template>
  <div class="page" v-loading="loading">
    <el-alert class="mb" type="info" :closable="false" show-icon :title="pageHint" />

    <el-card class="card">
      <template #header>
        <div class="header">
          <span>{{ platform === 'android' ? 'Android（APK）' : 'iOS（TestFlight）' }}</span>
          <el-tag :type="form.enabled ? 'success' : 'info'" size="small">
            {{ form.enabled ? '已开启提醒' : '未开启' }}
          </el-tag>
        </div>
      </template>

      <el-form label-position="top" class="form">
        <el-form-item label="开启更新提醒">
          <el-switch v-model="form.enabled" />
        </el-form-item>

        <el-form-item
          :label="platform === 'ios' ? '现在要推的构建号' : '现在要推的版本号'"
          required
        >
          <el-input
            v-model="form.target"
            :placeholder="platform === 'ios' ? '例如 20' : '例如 1.1.0'"
            maxlength="32"
          />
        </el-form-item>

        <el-form-item label="强制更新">
          <div class="switch-row">
            <el-switch v-model="form.force" />
            <span class="hint inline">
              打开：低于上面这个包的用户必须更新才能继续用。关闭：只弹提醒，可以点「稍后再说」。
            </span>
          </div>
        </el-form-item>

        <el-form-item v-if="platform === 'android'" label="上传 APK 安装包">
          <div class="upload-row">
            <el-button :loading="uploading" @click="pickApk">选择并上传 APK</el-button>
            <span class="hint inline">
              {{
                uploading
                  ? '上传中，大文件可能需要一两分钟…'
                  : '上传到服务器本地并覆盖旧包，下载链接走稳定地址（不经 OSS）。'
              }}
            </span>
          </div>
          <input
            ref="apkInput"
            type="file"
            accept=".apk,application/vnd.android.package-archive"
            class="hidden-input"
            @change="onApkPicked"
          />
        </el-form-item>

        <el-form-item :label="platform === 'android' ? 'APK 下载链接' : 'TestFlight 公测链接'">
          <el-input
            v-model="form.download_url"
            :placeholder="
              platform === 'android'
                ? '上传后自动生成，也可手动粘贴外部链接'
                : 'https://testflight.apple.com/join/xxxx'
            "
            maxlength="1024"
          />
          <div v-if="platform === 'ios'" class="hint">
            公测邀请链接一般固定，换构建通常不用改这个。
          </div>
        </el-form-item>

        <el-form-item v-if="qrDataUrl" :label="platform === 'android' ? '下载二维码' : 'TestFlight 二维码'">
          <div class="qr-box">
            <img :src="qrDataUrl" alt="下载二维码" class="qr-img" />
            <div class="qr-actions">
              <el-button @click="downloadQr">下载二维码图片</el-button>
              <el-button @click="copyLink">复制链接</el-button>
              <div class="hint">
                {{
                  platform === 'android'
                    ? '首次安装可把二维码发给用户扫码下载。'
                    : '可把二维码发给用户，扫码打开 TestFlight 公测页。'
                }}
              </div>
            </div>
          </div>
        </el-form-item>

        <el-form-item label="弹窗标题">
          <el-input v-model="form.title" maxlength="64" show-word-limit />
        </el-form-item>
        <el-form-item label="更新说明（给用户看）">
          <el-input
            v-model="form.changelog"
            type="textarea"
            :rows="4"
            placeholder="例如：修复作业提交问题，建议更新"
            maxlength="4000"
            show-word-limit
          />
        </el-form-item>

        <el-form-item>
          <el-button type="primary" :loading="saving" @click="onSave">保存</el-button>
          <span v-if="form.updated_at" class="meta">
            上次保存 {{ formatTime(form.updated_at) }}
          </span>
        </el-form-item>
      </el-form>
    </el-card>
  </div>
</template>

<script setup lang="ts">
import { computed, onMounted, reactive, ref, watch } from 'vue'
import { useRoute } from 'vue-router'
import { ElMessage } from 'element-plus'
import QRCode from 'qrcode'
import {
  type AppPlatform,
  type AppReleaseConfig,
  fetchAppReleases,
  saveAppRelease,
  uploadAndroidApk,
} from '../api/appReleases'
import { useAuthStore } from '../stores/auth'

type FormRow = {
  enabled: boolean
  force: boolean
  target: string
  download_url: string
  title: string
  changelog: string
  updated_at?: string | null
}

const route = useRoute()
const auth = useAuthStore()
const loading = ref(false)
const saving = ref(false)

const platform = computed<AppPlatform>(() =>
  route.meta.platform === 'ios' ? 'ios' : 'android',
)

const pageHint = computed(() =>
  platform.value === 'ios'
    ? '苹果安装包仍在 App Store Connect 上传；本页只负责提醒用户去 TestFlight 更新。公开下载页：/download/'
    : '可直接上传 APK（每次覆盖服务器上的同一文件），或粘贴外部下载链接。公开下载页：/download/',
)

const apkInput = ref<HTMLInputElement | null>(null)
const uploading = ref(false)

function pickApk() {
  apkInput.value?.click()
}

async function onApkPicked(ev: Event) {
  const input = ev.target as HTMLInputElement
  const file = input.files?.[0]
  input.value = ''
  if (!file || !auth.state.token) return
  if (!file.name.toLowerCase().endsWith('.apk')) {
    ElMessage.warning('请选择 .apk 文件')
    return
  }
  uploading.value = true
  try {
    const saved = await uploadAndroidApk(auth.state.token, file)
    apply(saved)
    ElMessage.success('APK 已上传，下载链接已自动填好')
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '上传失败')
  } finally {
    uploading.value = false
  }
}

function blank(): FormRow {
  return {
    enabled: false,
    force: false,
    target: platform.value === 'ios' ? '1' : '1.0.0',
    download_url: '',
    title: '发现新版本',
    changelog: '',
    updated_at: null,
  }
}

const form = reactive<FormRow>(blank())
const qrDataUrl = ref('')

async function refreshQr(url: string) {
  const target = url.trim()
  if (!target) {
    qrDataUrl.value = ''
    return
  }
  try {
    qrDataUrl.value = await QRCode.toDataURL(target, {
      width: 240,
      margin: 2,
      errorCorrectionLevel: 'M',
    })
  } catch {
    qrDataUrl.value = ''
  }
}

function downloadQr() {
  if (!qrDataUrl.value) return
  const a = document.createElement('a')
  a.href = qrDataUrl.value
  a.download =
    platform.value === 'android' ? 'cici-android-download-qr.png' : 'cici-ios-testflight-qr.png'
  a.click()
}

async function copyLink() {
  const url = form.download_url.trim()
  if (!url) return
  try {
    await navigator.clipboard.writeText(url)
    ElMessage.success('链接已复制')
  } catch {
    ElMessage.error('复制失败，请手动选中链接复制')
  }
}

function softMin() {
  return platform.value === 'ios' ? '0' : '0.0.0'
}

function isForcedConfig(row: AppReleaseConfig) {
  const latest = row.latest_version.trim()
  const minimum = row.min_version.trim()
  if (!latest || !minimum) return false
  if (row.platform === 'ios') {
    const a = Number(latest)
    const b = Number(minimum)
    return Number.isFinite(a) && Number.isFinite(b) && a === b && a > 0
  }
  return latest === minimum
}

function apply(row: AppReleaseConfig) {
  form.enabled = row.enabled
  form.force = isForcedConfig(row)
  form.target = row.latest_version || blank().target
  form.download_url = row.download_url || ''
  form.title = row.title || '发现新版本'
  form.changelog = row.changelog || ''
  form.updated_at = row.updated_at
}

function isBuildNumber(raw: string) {
  return /^\d+$/.test(raw.trim())
}

async function load() {
  if (!auth.state.token) return
  loading.value = true
  try {
    const rows = await fetchAppReleases(auth.state.token)
    const row = rows.find((item) => item.platform === platform.value)
    if (row) apply(row)
    else Object.assign(form, blank())
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '加载失败')
  } finally {
    loading.value = false
  }
}

async function onSave() {
  if (!auth.state.token) return
  const target = form.target.trim()
  if (!target) {
    ElMessage.warning(platform.value === 'ios' ? '请填写构建号' : '请填写版本号')
    return
  }
  if (platform.value === 'ios' && !isBuildNumber(target)) {
    ElMessage.warning('构建号只能是数字，例如 20')
    return
  }
  if (form.enabled && !form.download_url.trim()) {
    ElMessage.warning(
      platform.value === 'android' ? '开启前请填写 APK 下载链接' : '开启前请填写 TestFlight 链接',
    )
    return
  }

  saving.value = true
  try {
    const saved = await saveAppRelease(auth.state.token, platform.value, {
      latest_version: target,
      min_version: form.force ? target : softMin(),
      download_url: form.download_url.trim(),
      title: form.title.trim() || '发现新版本',
      changelog: form.changelog,
      enabled: form.enabled,
    })
    apply(saved)
    ElMessage.success('已保存')
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '保存失败')
  } finally {
    saving.value = false
  }
}

function formatTime(raw?: string | null) {
  if (!raw) return ''
  const d = new Date(raw)
  if (Number.isNaN(d.getTime())) return raw
  return d.toLocaleString()
}

watch(
  () => platform.value,
  () => {
    Object.assign(form, blank())
    qrDataUrl.value = ''
    void load()
  },
)

watch(
  () => form.download_url,
  (url) => {
    void refreshQr(url)
  },
)

onMounted(() => {
  void load()
})
</script>

<style scoped>
.page {
  display: flex;
  flex-direction: column;
  gap: 12px;
}
.mb {
  margin-bottom: 12px;
}
.card {
  width: 100%;
}
.header {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 12px;
}
.form {
  width: 100%;
}
.switch-row {
  display: flex;
  align-items: center;
  gap: 16px;
  width: 100%;
}
.hint {
  margin-top: 6px;
  color: #909399;
  font-size: 12px;
  line-height: 1.5;
}
.hint.inline {
  margin-top: 0;
  flex: 1;
}
.meta {
  margin-left: 12px;
  color: #909399;
  font-size: 12px;
}
.upload-row {
  display: flex;
  align-items: center;
  gap: 28px;
}
.upload-row .hint.inline {
  line-height: 1.4;
}
.hidden-input {
  display: none;
}
.qr-box {
  display: flex;
  align-items: flex-start;
  gap: 20px;
  flex-wrap: wrap;
}
.qr-img {
  width: 240px;
  height: 240px;
  border: 1px solid #ebeef5;
  border-radius: 8px;
  background: #fff;
}
.qr-actions {
  display: flex;
  flex-direction: column;
  align-items: flex-start;
  gap: 10px;
  padding-top: 8px;
}
</style>
