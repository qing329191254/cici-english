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

        <template v-if="platform === 'android'">
          <el-form-item label="现在要推的版本号" required>
            <el-input v-model="form.target" placeholder="例如 1.1.0" maxlength="32" />
          </el-form-item>
        </template>

        <template v-else>
          <el-form-item v-if="form.asc_configured" label="最新提交构建的审核进度">
            <div class="readonly-block">
              <span class="build-num">{{ form.asc_latest_build || '—' }}</span>
              <el-tag v-if="latestBuildState" :type="latestBuildState.type" size="small">
                {{ latestBuildState.label }}
              </el-tag>
              <el-button size="small" :loading="refreshing" @click="onRefreshAsc">
                刷新状态
              </el-button>
            </div>
            <div class="hint">
              状态每 10 分钟自动同步一次，也可手动刷新；状态变为「测试中」后，下方「可推构建号」会自动变为该构建。
            </div>
          </el-form-item>

          <el-form-item label="当前可推构建号（TestFlight 测试中）">
            <div class="readonly-block">
              <span class="build-num">{{ ascDisplayBuild }}</span>
              <el-tag v-if="form.asc_configured" type="success" size="small">App Store Connect 同步</el-tag>
              <el-tag v-else type="warning" size="small">未配置 ASC，使用数据库备用值</el-tag>
            </div>
            <div v-if="form.asc_configured && form.asc_last_sync_at" class="hint">
              上次同步 {{ formatTime(form.asc_last_sync_at) }}
              <span v-if="form.asc_last_error" class="warn">（同步异常，已用缓存：{{ form.asc_last_error }}）</span>
            </div>
            <div v-if="form.asc_configured && !form.asc_latest_approved_build" class="hint">
              {{
                awaitingStart
                  ? `构建 ${form.asc_latest_build} 已过审但还没开始测试。请到 App Store Connect 点「通知测试员」或「开始测试」，再回来刷新状态。`
                  : '暂无测试中的构建，开始测试后这里会自动出现构建号。'
              }}
            </div>
            <div v-if="!form.asc_configured" class="hint">
              在服务器 .env 配置 ASC 密钥后，将自动读取已通过 Beta 审核的最高构建号，避免误推未过审包。
            </div>
          </el-form-item>

          <el-form-item label="TestFlight 公测链接">
            <div class="readonly-block">
              <span class="link-text">{{ ascDisplayLink || '（暂无）' }}</span>
              <el-button v-if="ascDisplayLink" link type="primary" @click="copyAscLink">复制</el-button>
            </div>
            <div class="hint">外链由 ASC 外部测试组的公开链接读取；未配置 ASC 时使用下方备用值。</div>
            <el-input
              v-if="!form.asc_configured"
              v-model="form.fallback_download_url"
              placeholder="https://testflight.apple.com/join/xxxx"
              maxlength="1024"
              class="mt-sm"
            />
          </el-form-item>

          <el-form-item v-if="qrDataUrl" label="TestFlight 二维码">
            <div class="qr-box">
              <img :src="qrDataUrl" alt="TestFlight 二维码" class="qr-img" />
              <div class="qr-actions">
                <el-button @click="downloadQr">下载二维码图片</el-button>
                <el-button @click="copyAscLink">复制链接</el-button>
                <div class="hint">可把二维码发给用户，扫码打开 TestFlight 公测页。</div>
              </div>
            </div>
          </el-form-item>
        </template>

        <el-form-item label="强制更新">
          <div class="switch-row">
            <el-switch v-model="form.force" />
            <span class="hint inline">
              {{
                platform === 'ios'
                  ? '打开：低于「可推构建号」的用户必须更新；还没开始测试的构建不会推送给用户。'
                  : '打开：低于上面这个包的用户必须更新才能继续用。关闭：只弹提醒，可以点「稍后再说」。'
              }}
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

        <el-form-item v-if="platform === 'android'" label="APK 下载链接">
          <el-input
            v-model="form.download_url"
            placeholder="上传后自动生成，也可手动粘贴外部链接"
            maxlength="1024"
          />
        </el-form-item>

        <el-form-item v-if="platform === 'android' && qrDataUrl" label="下载二维码">
          <div class="qr-box">
            <img :src="qrDataUrl" alt="下载二维码" class="qr-img" />
            <div class="qr-actions">
              <el-button @click="downloadQr">下载二维码图片</el-button>
              <el-button @click="copyLink">复制链接</el-button>
              <div class="hint">首次安装可把二维码发给用户扫码下载。</div>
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
  IOS_FORCE_MIN_MARKER,
  type AppPlatform,
  type AppReleaseConfig,
  fetchAppReleases,
  refreshIosAsc,
  saveAppRelease,
  uploadAndroidApk,
} from '../api/appReleases'
import { useAuthStore } from '../stores/auth'

type FormRow = {
  enabled: boolean
  force: boolean
  target: string
  download_url: string
  fallback_download_url: string
  title: string
  changelog: string
  updated_at?: string | null
  asc_configured: boolean
  asc_latest_approved_build?: string | null
  asc_public_link?: string | null
  asc_last_sync_at?: string | null
  asc_last_error?: string | null
  asc_latest_build?: string | null
  asc_latest_build_state?: string | null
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
    ? '构建号与 TestFlight 链接由 App Store Connect 自动同步（需服务器配置密钥）；本页只负责开关、强制策略与弹窗文案。公开下载页：/download/'
    : '可直接上传 APK（每次覆盖服务器上的同一文件），或粘贴外部下载链接。公开下载页：/download/',
)

const ascDisplayBuild = computed(() => {
  if (form.asc_configured) {
    // 已配置 ASC 时只展示真实来自 Apple 的过审构建，不用数据库备用值冒充
    return form.asc_latest_approved_build || '—'
  }
  return form.target || '—'
})

// ASC externalBuildState 原始值 → 中文状态
const BUILD_STATE_MAP: Record<string, { label: string; type: 'success' | 'warning' | 'danger' | 'info' }> = {
  PROCESSING: { label: '苹果处理中', type: 'info' },
  WAITING_FOR_BETA_REVIEW: { label: '等待审核', type: 'warning' },
  IN_BETA_REVIEW: { label: '审核中', type: 'warning' },
  BETA_APPROVED: { label: '审核通过，待开始测试', type: 'warning' },
  READY_FOR_BETA_TESTING: { label: '待开始测试', type: 'warning' },
  IN_BETA_TESTING: { label: '测试中', type: 'success' },
  BETA_REJECTED: { label: '审核被拒', type: 'danger' },
  READY_FOR_BETA_SUBMISSION: { label: '待提交审核', type: 'info' },
  MISSING_EXPORT_COMPLIANCE: { label: '缺少出口合规信息', type: 'danger' },
  IN_EXPORT_COMPLIANCE_REVIEW: { label: '出口合规审核中', type: 'warning' },
  PROCESSING_EXCEPTION: { label: '苹果处理失败', type: 'danger' },
  NOT_APPLICABLE: { label: '不适用', type: 'info' },
  EXPIRED: { label: '已失效', type: 'info' },
}

// 审核已过但还没对外发布：此时不算可推构建号
const awaitingStart = computed(() =>
  ['BETA_APPROVED', 'READY_FOR_BETA_TESTING'].includes(form.asc_latest_build_state || ''),
)

const latestBuildState = computed(() => {
  const raw = (form.asc_latest_build_state || '').trim()
  if (!raw) return null
  return BUILD_STATE_MAP[raw] || { label: raw, type: 'info' as const }
})

const ascDisplayLink = computed(() => {
  if (form.asc_configured && form.asc_public_link) {
    return form.asc_public_link
  }
  if (form.asc_configured && form.download_url) {
    return form.download_url
  }
  return form.fallback_download_url.trim() || form.download_url
})

const apkInput = ref<HTMLInputElement | null>(null)
const uploading = ref(false)
const refreshing = ref(false)

async function onRefreshAsc() {
  if (!auth.state.token) return
  refreshing.value = true
  try {
    const row = await refreshIosAsc(auth.state.token)
    apply(row)
    ElMessage.success('已同步最新审核状态')
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '同步失败')
  } finally {
    refreshing.value = false
  }
}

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
    fallback_download_url: '',
    title: '发现新版本',
    changelog: '',
    updated_at: null,
    asc_configured: false,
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

async function copyAscLink() {
  const url = ascDisplayLink.value
  if (!url) return
  try {
    await navigator.clipboard.writeText(url)
    ElMessage.success('链接已复制')
  } catch {
    ElMessage.error('复制失败')
  }
}

function softMin() {
  return platform.value === 'ios' ? '0' : '0.0.0'
}

function isForcedConfig(row: AppReleaseConfig) {
  if (row.platform === 'ios') {
    if (row.ios_force_update != null) return row.ios_force_update
    const minimum = row.min_version.trim()
    return minimum === IOS_FORCE_MIN_MARKER
  }
  const latest = row.latest_version.trim()
  const minimum = row.min_version.trim()
  if (!latest || !minimum) return false
  return latest === minimum
}

function apply(row: AppReleaseConfig) {
  form.enabled = row.enabled
  form.force = isForcedConfig(row)
  form.target = row.latest_version || blank().target
  form.download_url = row.download_url || ''
  form.fallback_download_url = row.asc_configured ? '' : row.download_url || ''
  form.title = row.title || '发现新版本'
  form.changelog = row.changelog || ''
  form.updated_at = row.updated_at
  form.asc_configured = Boolean(row.asc_configured)
  form.asc_latest_approved_build = row.asc_latest_approved_build
  form.asc_public_link = row.asc_public_link
  form.asc_last_sync_at = row.asc_last_sync_at
  form.asc_last_error = row.asc_last_error
  form.asc_latest_build = row.asc_latest_build
  form.asc_latest_build_state = row.asc_latest_build_state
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

  if (platform.value === 'android') {
    const target = form.target.trim()
    if (!target) {
      ElMessage.warning('请填写版本号')
      return
    }
    if (form.enabled && !form.download_url.trim()) {
      ElMessage.warning('开启前请填写 APK 下载链接')
      return
    }
  } else {
    const linkOk = Boolean(ascDisplayLink.value.trim())
    if (form.enabled && !linkOk) {
      ElMessage.warning('开启前需要可用的 TestFlight 链接（配置 ASC 或填写备用链接）')
      return
    }
  }

  saving.value = true
  try {
    const body =
      platform.value === 'ios'
        ? {
            latest_version: form.target.trim() || '0',
            min_version: form.force ? IOS_FORCE_MIN_MARKER : softMin(),
            download_url: form.fallback_download_url.trim(),
            title: form.title.trim() || '发现新版本',
            changelog: form.changelog,
            enabled: form.enabled,
          }
        : {
            latest_version: form.target.trim(),
            min_version: form.force ? form.target.trim() : softMin(),
            download_url: form.download_url.trim(),
            title: form.title.trim() || '发现新版本',
            changelog: form.changelog,
            enabled: form.enabled,
          }
    const saved = await saveAppRelease(auth.state.token, platform.value, body)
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
  () => (platform.value === 'ios' ? ascDisplayLink.value : form.download_url),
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
.hint .warn {
  color: #e6a23c;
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
.readonly-block {
  display: flex;
  align-items: center;
  flex-wrap: wrap;
  gap: 10px;
  width: 100%;
}
.build-num {
  font-size: 22px;
  font-weight: 700;
  color: #303133;
}
.link-text {
  word-break: break-all;
  color: #409eff;
  flex: 1;
  min-width: 200px;
}
.mt-sm {
  margin-top: 8px;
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