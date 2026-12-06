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
      <el-table-column label="积分" width="90">
        <template #default="{ row }">
          {{ row.role === 'student' ? (row.points ?? 0) : '—' }}
        </template>
      </el-table-column>
      <el-table-column label="状态" width="90">
        <template #default="{ row }">
          <el-tag :type="row.status === 'active' ? 'success' : 'info'" size="small">
            {{ row.status === 'active' ? '启用' : '禁用' }}
          </el-tag>
        </template>
      </el-table-column>
      <el-table-column label="操作" width="360" fixed="right">
        <template #default="{ row }">
          <el-button link type="primary" @click="openEdit(row)">编辑</el-button>
          <el-button
            v-if="row.role === 'student'"
            link
            type="primary"
            @click="onAdjustPoints(row)"
          >
            调整积分
          </el-button>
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
        <el-input v-model="form.password" placeholder="发给用户的初始密码" />
      </el-form-item>
    </el-form>
    <template #footer>
      <el-button @click="dialogVisible = false">取消</el-button>
      <el-button type="primary" :loading="saving" @click="onSubmit">保存</el-button>
    </template>
  </el-dialog>
</template>

<script setup lang="ts">
import { computed, onMounted, reactive, ref, watch } from 'vue'
import { ElMessage, ElMessageBox } from 'element-plus'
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
  password: '123456',
})

function openCreate() {
  editing.value = null
  form.username = ''
  form.nickname = ''
  form.role = 'student'
  form.className = ''
  form.password = '123456'
  dialogVisible.value = true
}

function openEdit(row: AdminUser) {
  editing.value = row
  form.username = row.username
  form.nickname = row.nickname
  form.role = row.role
  form.className = row.className || ''
  form.password = '123456'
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
      await store.add({
        username: form.username,
        nickname: form.nickname,
        role: form.role,
        className: form.role === 'student' ? form.className : undefined,
        password: form.password,
      })
      ElMessage.success(`已添加，初始密码：${form.password.trim() || '123456'}`)
    }
    dialogVisible.value = false
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '保存失败')
  } finally {
    saving.value = false
  }
}

async function onResetPwd(row: AdminUser) {
  await ElMessageBox.confirm(`将 ${row.username} 的密码重置为 123456？`, '重置密码')
  try {
    await store.resetPassword(row.id, '123456')
    ElMessage.success('密码已重置为 123456')
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '重置失败')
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

async function onAdjustPoints(row: AdminUser) {
  try {
    const { value } = await ElMessageBox.prompt('变动积分（正数增加、负数扣减）', '调整积分', {
      inputPlaceholder: '如 50 或 -20',
      inputValue: '10',
    })
    const delta = Number(value)
    if (!Number.isFinite(delta) || delta === 0) {
      ElMessage.warning('请输入非零数字')
      return
    }
    const title = `运营调整：${row.nickname || row.username}`
    const next = await store.adjustPoints(row.id, delta, title)
    ElMessage.success(`已调整，当前积分 ${next}`)
  } catch (e) {
    if (e !== 'cancel' && !(e instanceof Error && e.message === 'cancel')) {
      ElMessage.error(e instanceof Error ? e.message : '调整失败')
    }
  }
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
</style>
