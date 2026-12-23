<template>
  <el-card v-loading="store.loading">
    <template #header>
      <div class="row">
        <span>账号管理</span>
        <el-button type="primary" @click="openCreate">添加用户</el-button>
      </div>
    </template>

    <div class="filters">
      <el-input
        v-model="keyword"
        clearable
        placeholder="搜索手机号 / 昵称 / 班级"
        style="width: 220px"
      />
      <el-select v-model="role" clearable placeholder="角色" style="width: 120px">
        <el-option label="学生" value="student" />
        <el-option label="老师" value="teacher" />
      </el-select>
      <el-select v-model="status" clearable placeholder="状态" style="width: 120px">
        <el-option label="启用" value="active" />
        <el-option label="禁用" value="disabled" />
      </el-select>
    </div>

    <el-table :data="pagedRows" stripe>
      <el-table-column prop="username" label="手机号" width="140" />
      <el-table-column prop="nickname" label="昵称" min-width="120" />
      <el-table-column label="角色" width="90">
        <template #default="{ row }">
          <el-tag :type="row.role === 'teacher' ? 'warning' : 'success'" size="small">
            {{ row.role === 'teacher' ? '老师' : '学生' }}
          </el-tag>
        </template>
      </el-table-column>
      <el-table-column prop="className" label="班级" min-width="120">
        <template #default="{ row }">{{ row.className || '—' }}</template>
      </el-table-column>
      <el-table-column label="密码" width="100">
        <template #default>已设置</template>
      </el-table-column>
      <el-table-column label="积分" width="100">
        <template #default="{ row }">
          <el-button
            v-if="row.role === 'student'"
            link
            type="primary"
            @click="openLedger(row)"
          >
            {{ row.points ?? 0 }}
          </el-button>
          <span v-else>—</span>
        </template>
      </el-table-column>
      <el-table-column label="状态" width="90">
        <template #default="{ row }">
          <el-tag :type="row.status === 'active' ? 'success' : 'info'" size="small">
            {{ row.status === 'active' ? '启用' : '禁用' }}
          </el-tag>
        </template>
      </el-table-column>
      <el-table-column label="操作" width="420" fixed="right">
        <template #default="{ row }">
          <el-button link type="primary" @click="openEdit(row)">编辑</el-button>
          <template v-if="row.role === 'student'">
            <el-button link type="primary" @click="openAdjust(row)">调整积分</el-button>
            <el-button link type="primary" @click="openLedger(row)">积分明细</el-button>
          </template>
          <el-button link type="primary" @click="onResetPwd(row)">重置密码</el-button>
          <el-button link type="warning" @click="onToggleStatus(row)">
            {{ row.status === 'active' ? '禁用' : '启用' }}
          </el-button>
          <el-button link type="danger" @click="onRemove(row)">删除</el-button>
        </template>
      </el-table-column>
    </el-table>
    <div class="pager">
      <el-pagination
        v-model:current-page="page"
        v-model:page-size="pageSize"
        layout="total, sizes, prev, pager, next"
        :total="rows.length"
        :page-sizes="[10, 20, 50]"
        background
      />
    </div>
  </el-card>

  <el-dialog
    v-model="dialogVisible"
    :title="editing ? '编辑用户' : '添加用户'"
    width="480px"
    destroy-on-close
  >
    <el-form :model="form" label-width="90px">
      <el-form-item label="手机号" required>
        <el-input
          v-model="form.username"
          :disabled="!!editing"
          placeholder="如 13800138000"
        />
      </el-form-item>
      <el-form-item label="昵称" required>
        <el-input v-model="form.nickname" placeholder="显示名称" />
      </el-form-item>
      <el-form-item label="角色" required>
        <el-radio-group v-model="form.role">
          <el-radio value="student">学生</el-radio>
          <el-radio value="teacher">老师</el-radio>
        </el-radio-group>
      </el-form-item>
      <el-form-item label="班级" v-if="form.role === 'student'">
        <el-input v-model="form.className" placeholder="可选" />
      </el-form-item>
      <el-form-item v-if="!editing" label="初始密码" required>
        <el-input v-model="form.password" maxlength="128" placeholder="发给用户的初始密码">
          <template #append>
            <el-button @click="form.password = randomPassword()">换一个</el-button>
          </template>
        </el-input>
      </el-form-item>
    </el-form>
    <template #footer>
      <el-button @click="dialogVisible = false">取消</el-button>
      <el-button type="primary" :loading="saving" @click="onSubmit">保存</el-button>
    </template>
  </el-dialog>

  <el-dialog v-model="resetVisible" title="重置密码" width="440px" destroy-on-close>
    <el-form label-width="90px" @submit.prevent="submitReset">
      <el-form-item label="账号">
        <span>{{ resetTarget?.username }}</span>
      </el-form-item>
      <el-form-item label="新密码" required>
        <el-input v-model="resetValue" maxlength="128" placeholder="至少 4 位">
          <template #append>
            <el-button @click="resetValue = randomPassword()">换一个</el-button>
          </template>
        </el-input>
      </el-form-item>
    </el-form>
    <template #footer>
      <el-button @click="resetVisible = false">取消</el-button>
      <el-button type="primary" :loading="resetSaving" @click="submitReset">确认重置</el-button>
    </template>
  </el-dialog>

  <el-dialog
    v-model="adjustVisible"
    title="调整积分"
    width="440px"
    destroy-on-close
    @closed="resetAdjustForm"
  >
    <el-form :model="adjustForm" label-width="90px">
      <el-form-item label="学生">
        <span>{{ adjustTarget?.nickname || adjustTarget?.username }}</span>
      </el-form-item>
      <el-form-item label="当前积分">
        <span>{{ adjustTarget?.points ?? 0 }}</span>
      </el-form-item>
      <el-form-item label="变动积分" required>
        <el-input-number
          v-model="adjustForm.delta"
          :step="10"
          controls-position="right"
          style="width: 100%"
        />
        <div class="hint">正数增加，负数扣减；调整后约 {{ adjustPreview }}</div>
      </el-form-item>
      <el-form-item label="调整说明" required>
        <el-input
          v-model="adjustForm.title"
          maxlength="128"
          show-word-limit
          placeholder="如：课堂奖励 / 补发 / 纠错扣减"
        />
      </el-form-item>
    </el-form>
    <template #footer>
      <el-button @click="adjustVisible = false">取消</el-button>
      <el-button type="primary" :loading="adjustSaving" @click="submitAdjust">确认调整</el-button>
    </template>
  </el-dialog>

  <el-drawer
    v-model="ledgerVisible"
    :title="ledgerTitle"
    size="560px"
    destroy-on-close
    @closed="resetLedger"
  >
    <div class="ledger-toolbar">
      <div class="ledger-points">
        当前积分 <strong>{{ ledgerPoints }}</strong>
      </div>
      <el-input
        v-model="ledgerKeyword"
        clearable
        placeholder="搜索说明"
        style="width: 180px"
        @clear="reloadLedger"
        @keyup.enter="reloadLedger"
      />
      <el-button @click="reloadLedger">搜索</el-button>
      <el-button type="primary" @click="openAdjustFromLedger">调整积分</el-button>
    </div>

    <el-table v-loading="ledgerLoading" :data="ledgerItems" stripe height="calc(100vh - 180px)">
      <el-table-column label="时间" width="170">
        <template #default="{ row }">{{ formatTime(row.created_at) }}</template>
      </el-table-column>
      <el-table-column prop="title" label="说明" min-width="160" show-overflow-tooltip />
      <el-table-column label="变动" width="90">
        <template #default="{ row }">
          <span :class="row.delta >= 0 ? 'delta-plus' : 'delta-minus'">
            {{ row.delta > 0 ? `+${row.delta}` : row.delta }}
          </span>
        </template>
      </el-table-column>
      <el-table-column label="操作人" width="110" show-overflow-tooltip>
        <template #default="{ row }">
          {{ row.actor_nickname || row.actor_username || '系统' }}
        </template>
      </el-table-column>
    </el-table>

    <div class="ledger-pager">
      <el-button :disabled="ledgerOffset <= 0 || ledgerLoading" @click="prevLedgerPage">
        上一页
      </el-button>
      <el-button :disabled="!ledgerHasMore || ledgerLoading" @click="nextLedgerPage">
        下一页
      </el-button>
    </div>
  </el-drawer>
</template>

<script setup lang="ts">
import { computed, onMounted, reactive, ref, watch } from 'vue'
import { ElMessage, ElMessageBox } from 'element-plus'
import type { PointsLedgerItem } from '../api/points'
import { useUsersStore } from '../stores/users'
import type { AdminUser, UserRole, UserStatus } from '../types'

const store = useUsersStore()

const keyword = ref('')
const role = ref<UserRole | ''>('')
const status = ref<UserStatus | ''>('')
const page = ref(1)
const pageSize = ref(10)
const saving = ref(false)

const rows = computed(() =>
  store.list({
    role: role.value,
    status: status.value,
    keyword: keyword.value,
  }),
)

const pagedRows = computed(() => {
  const start = (page.value - 1) * pageSize.value
  return rows.value.slice(start, start + pageSize.value)
})

watch([keyword, role, status, pageSize], () => {
  page.value = 1
})

onMounted(async () => {
  try {
    await store.fetchAll()
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '加载用户失败')
  }
})

const dialogVisible = ref(false)
const editing = ref<AdminUser | null>(null)
const form = reactive({
  username: '',
  nickname: '',
  role: 'student' as UserRole,
  className: '',
  password: '',
})

// 去掉 0/o、1/l/i 这类容易抄错的字符
const PASSWORD_CHARS = 'abcdefghjkmnpqrstuvwxyz23456789'

function randomPassword(length = 8) {
  const picks = crypto.getRandomValues(new Uint32Array(length))
  return Array.from(picks, (n) => PASSWORD_CHARS[n % PASSWORD_CHARS.length]).join('')
}

function openCreate() {
  editing.value = null
  form.username = ''
  form.nickname = ''
  form.role = 'student'
  form.className = ''
  form.password = randomPassword()
  dialogVisible.value = true
}

function openEdit(row: AdminUser) {
  editing.value = row
  form.username = row.username
  form.nickname = row.nickname
  form.role = row.role
  form.className = row.className || ''
  form.password = ''
  dialogVisible.value = true
}

async function onSubmit() {
  saving.value = true
  try {
    if (editing.value) {
      await store.update(editing.value.id, {
        nickname: form.nickname,
        role: form.role,
        className: form.role === 'student' ? form.className : '',
      })
      ElMessage.success('已更新')
    } else {
      const password = form.password.trim()
      if (password.length < 4) {
        ElMessage.warning('初始密码至少 4 位')
        return
      }
      await store.add({
        username: form.username,
        nickname: form.nickname,
        role: form.role,
        className: form.role === 'student' ? form.className : undefined,
        password,
      })
      ElMessageBox.alert(`${form.username.trim()} 的初始密码：${password}`, '已添加').catch(
        () => {},
      )
    }
    dialogVisible.value = false
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '保存失败')
  } finally {
    saving.value = false
  }
}

const resetVisible = ref(false)
const resetSaving = ref(false)
const resetTarget = ref<AdminUser | null>(null)
const resetValue = ref('')

function onResetPwd(row: AdminUser) {
  resetTarget.value = row
  resetValue.value = randomPassword()
  resetVisible.value = true
}

async function submitReset() {
  const row = resetTarget.value
  if (!row) return
  const password = resetValue.value.trim()
  if (password.length < 4) {
    ElMessage.warning('新密码至少 4 位')
    return
  }
  resetSaving.value = true
  try {
    await store.resetPassword(row.id, password)
    resetVisible.value = false
    ElMessageBox.alert(`${row.username} 的新密码：${password}`, '密码已重置').catch(() => {})
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '重置失败')
  } finally {
    resetSaving.value = false
  }
}

async function onToggleStatus(row: AdminUser) {
  const next = row.status === 'active' ? 'disabled' : 'active'
  const label = next === 'disabled' ? '禁用' : '启用'
  await ElMessageBox.confirm(`确认${label}用户 ${row.username}？`, label)
  try {
    await store.setStatus(row.id, next)
    ElMessage.success(`已${label}`)
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : `${label}失败`)
  }
}

const adjustVisible = ref(false)
const adjustSaving = ref(false)
const adjustTarget = ref<AdminUser | null>(null)
const adjustForm = reactive({
  delta: 10,
  title: '',
})

const adjustPreview = computed(() => {
  const current = adjustTarget.value?.points ?? 0
  const delta = Number(adjustForm.delta) || 0
  return current + delta
})

function resetAdjustForm() {
  adjustTarget.value = null
  adjustForm.delta = 10
  adjustForm.title = ''
}

function openAdjust(row: AdminUser) {
  adjustTarget.value = row
  adjustForm.delta = 10
  adjustForm.title = ''
  adjustVisible.value = true
}

function openAdjustFromLedger() {
  if (!ledgerUser.value) return
  openAdjust(ledgerUser.value)
}

async function submitAdjust() {
  const row = adjustTarget.value
  if (!row) return
  const delta = Number(adjustForm.delta)
  if (!Number.isFinite(delta) || delta === 0) {
    ElMessage.warning('请输入非零变动积分')
    return
  }
  const title = adjustForm.title.trim()
  if (!title) {
    ElMessage.warning('请填写调整说明')
    return
  }
  if (adjustPreview.value < 0) {
    ElMessage.warning('调整后积分不能为负')
    return
  }
  adjustSaving.value = true
  try {
    const next = await store.adjustPoints(row.id, delta, title)
    ElMessage.success(`已调整，当前积分 ${next}`)
    adjustVisible.value = false
    if (ledgerVisible.value && ledgerUser.value?.id === row.id) {
      ledgerPoints.value = next
      await reloadLedger()
    }
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '调整失败')
  } finally {
    adjustSaving.value = false
  }
}

const ledgerVisible = ref(false)
const ledgerLoading = ref(false)
const ledgerUser = ref<AdminUser | null>(null)
const ledgerItems = ref<PointsLedgerItem[]>([])
const ledgerPoints = ref(0)
const ledgerHasMore = ref(false)
const ledgerOffset = ref(0)
const ledgerLimit = 20
const ledgerKeyword = ref('')

const ledgerTitle = computed(() => {
  const u = ledgerUser.value
  if (!u) return '积分明细'
  return `积分明细 · ${u.nickname || u.username}`
})

function resetLedger() {
  ledgerUser.value = null
  ledgerItems.value = []
  ledgerPoints.value = 0
  ledgerHasMore.value = false
  ledgerOffset.value = 0
  ledgerKeyword.value = ''
}

function formatTime(iso: string) {
  const d = new Date(iso)
  if (Number.isNaN(d.getTime())) return iso
  const pad = (n: number) => String(n).padStart(2, '0')
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())} ${pad(d.getHours())}:${pad(d.getMinutes())}`
}

async function loadLedgerPage() {
  const user = ledgerUser.value
  if (!user) return
  ledgerLoading.value = true
  try {
    const res = await store.loadLedger(user.id, {
      limit: ledgerLimit,
      offset: ledgerOffset.value,
      q: ledgerKeyword.value,
    })
    ledgerItems.value = res.items
    ledgerHasMore.value = res.hasMore
    ledgerPoints.value = res.points
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '加载积分明细失败')
  } finally {
    ledgerLoading.value = false
  }
}

async function openLedger(row: AdminUser) {
  ledgerUser.value = row
  ledgerOffset.value = 0
  ledgerKeyword.value = ''
  ledgerVisible.value = true
  await loadLedgerPage()
}

async function reloadLedger() {
  ledgerOffset.value = 0
  await loadLedgerPage()
}

async function prevLedgerPage() {
  ledgerOffset.value = Math.max(0, ledgerOffset.value - ledgerLimit)
  await loadLedgerPage()
}

async function nextLedgerPage() {
  if (!ledgerHasMore.value) return
  ledgerOffset.value += ledgerLimit
  await loadLedgerPage()
}

async function onRemove(row: AdminUser) {
  await ElMessageBox.confirm(`删除用户 ${row.username}？此操作不可恢复。`, '删除用户', {
    type: 'warning',
  })
  try {
    await store.remove(row.id)
    ElMessage.success('已删除')
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '删除失败')
  }
}
</script>

<style scoped>
.row {
  display: flex;
  align-items: center;
  justify-content: space-between;
}
.filters {
  display: flex;
  gap: 12px;
  margin-bottom: 16px;
  flex-wrap: wrap;
}
.pager {
  display: flex;
  justify-content: flex-end;
  margin-top: 16px;
}
.hint {
  margin-top: 6px;
  font-size: 12px;
  color: #909399;
  line-height: 1.4;
}
.ledger-toolbar {
  display: flex;
  align-items: center;
  gap: 10px;
  margin-bottom: 14px;
  flex-wrap: wrap;
}
.ledger-points {
  margin-right: auto;
  color: #606266;
}
.ledger-points strong {
  color: #303133;
  font-size: 18px;
  margin-left: 6px;
}
.ledger-pager {
  display: flex;
  justify-content: flex-end;
  gap: 8px;
  margin-top: 14px;
}
.delta-plus {
  color: #67c23a;
  font-weight: 600;
}
.delta-minus {
  color: #f56c6c;
  font-weight: 600;
}
</style>
