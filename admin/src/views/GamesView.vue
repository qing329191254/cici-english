<template>
  <el-card>
    <template #header>
      <div class="row">
        <span>游戏</span>
        <el-tag type="info" effect="plain">运营元数据（玩法由 App 发版提供）</el-tag>
      </div>
    </template>

    <el-alert
      class="mb"
      type="info"
      :closable="false"
      show-icon
      title="当前仅支持配置已有玩法：改名、封面、上架/下架与排序。新增玩法需客户端发版。"
    />

    <el-table v-loading="loading" :data="games" stripe>
      <el-table-column label="封面" width="100">
        <template #default="{ row }">
          <el-image
            v-if="row.cover_url"
            :src="row.cover_url"
            fit="cover"
            class="cover"
            :preview-src-list="[row.cover_url]"
            preview-teleported
          />
          <div v-else class="cover placeholder">无封面</div>
        </template>
      </el-table-column>
      <el-table-column prop="title" label="游戏名" min-width="160" />
      <el-table-column prop="sort_order" label="排序" width="90" />
      <el-table-column label="状态" width="100">
        <template #default="{ row }">
          <el-tag :type="row.is_published ? 'success' : 'info'" size="small">
            {{ row.is_published ? '上架' : '下架' }}
          </el-tag>
        </template>
      </el-table-column>
      <el-table-column label="操作" width="280" fixed="right">
        <template #default="{ row }">
          <el-button link type="primary" @click="openEdit(row)">编辑</el-button>
          <el-button link type="primary" @click="pickCover(row)">换封面</el-button>
          <el-button link type="warning" @click="togglePublish(row)">
            {{ row.is_published ? '下架' : '上架' }}
          </el-button>
        </template>
      </el-table-column>
    </el-table>
  </el-card>

  <input
    ref="fileInput"
    type="file"
    accept="image/jpeg,image/png,image/webp,image/gif"
    class="hidden-input"
    @change="onCoverPicked"
  />

  <el-dialog v-model="dialogVisible" title="编辑游戏" width="480px" destroy-on-close>
    <el-form :model="form" label-width="90px">
      <el-form-item label="游戏名" required>
        <el-input v-model="form.title" maxlength="64" show-word-limit />
      </el-form-item>
      <el-form-item label="排序">
        <el-input-number v-model="form.sort_order" :step="10" />
      </el-form-item>
      <el-form-item label="上架">
        <el-switch v-model="form.is_published" />
      </el-form-item>
      <el-form-item v-if="editing?.cover_url" label="封面">
        <div class="cover-edit">
          <el-image :src="editing.cover_url" fit="cover" class="cover" />
          <el-button link type="danger" @click="clearCover">清除封面</el-button>
        </div>
      </el-form-item>
    </el-form>
    <template #footer>
      <el-button @click="dialogVisible = false">取消</el-button>
      <el-button type="primary" :loading="saving" @click="saveEdit">保存</el-button>
    </template>
  </el-dialog>
</template>

<script setup lang="ts">
import { onMounted, reactive, ref } from 'vue'
import { ElMessage, ElMessageBox } from 'element-plus'
import {
  fetchGames,
  updateGame,
  uploadGameCover,
  type GameCatalogItem,
} from '../api/games'
import { useAuthStore } from '../stores/auth'

const auth = useAuthStore()
const loading = ref(false)
const saving = ref(false)
const games = ref<GameCatalogItem[]>([])
const dialogVisible = ref(false)
const editing = ref<GameCatalogItem | null>(null)
const uploadTarget = ref<GameCatalogItem | null>(null)
const fileInput = ref<HTMLInputElement | null>(null)

const form = reactive({
  title: '',
  sort_order: 0,
  is_published: true,
})

async function load() {
  loading.value = true
  try {
    games.value = await fetchGames(auth.state.token)
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '加载失败')
  } finally {
    loading.value = false
  }
}

function openEdit(row: GameCatalogItem) {
  editing.value = row
  form.title = row.title
  form.sort_order = row.sort_order
  form.is_published = row.is_published
  dialogVisible.value = true
}

async function saveEdit() {
  if (!editing.value) return
  const title = form.title.trim()
  if (!title) {
    ElMessage.warning('请填写游戏名')
    return
  }
  saving.value = true
  try {
    const updated = await updateGame(auth.state.token, editing.value.id, {
      title,
      sort_order: form.sort_order,
      is_published: form.is_published,
    })
    replaceRow(updated)
    dialogVisible.value = false
    ElMessage.success('已保存')
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '保存失败')
  } finally {
    saving.value = false
  }
}

async function togglePublish(row: GameCatalogItem) {
  const next = !row.is_published
  try {
    await ElMessageBox.confirm(
      next ? `确定上架「${row.title}」？` : `确定下架「${row.title}」？下架后 App 列表将隐藏。`,
      '确认',
      { type: 'warning', confirmButtonText: '确定', cancelButtonText: '取消' },
    )
  } catch {
    return
  }
  try {
    const updated = await updateGame(auth.state.token, row.id, { is_published: next })
    replaceRow(updated)
    ElMessage.success(next ? '已上架' : '已下架')
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '操作失败')
  }
}

function pickCover(row: GameCatalogItem) {
  uploadTarget.value = row
  fileInput.value?.click()
}

async function onCoverPicked(ev: Event) {
  const input = ev.target as HTMLInputElement
  const file = input.files?.[0]
  input.value = ''
  const target = uploadTarget.value
  uploadTarget.value = null
  if (!file || !target) return
  if (file.size > 5 * 1024 * 1024) {
    ElMessage.warning('封面不能超过 5MB')
    return
  }
  try {
    const updated = await uploadGameCover(auth.state.token, target.id, file)
    replaceRow(updated)
    if (editing.value?.id === updated.id) {
      editing.value = updated
    }
    ElMessage.success('封面已更新')
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '上传失败')
  }
}

async function clearCover() {
  if (!editing.value) return
  try {
    await ElMessageBox.confirm('确定清除远程封面？App 将回退到本地默认图。', '确认', {
      type: 'warning',
      confirmButtonText: '清除',
      cancelButtonText: '取消',
    })
  } catch {
    return
  }
  try {
    const updated = await updateGame(auth.state.token, editing.value.id, {
      clear_cover: true,
    })
    replaceRow(updated)
    editing.value = updated
    ElMessage.success('已清除封面')
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '清除失败')
  }
}

function replaceRow(updated: GameCatalogItem) {
  const idx = games.value.findIndex((g) => g.id === updated.id)
  if (idx >= 0) {
    games.value[idx] = updated
    games.value = [...games.value].sort(
      (a, b) => a.sort_order - b.sort_order || a.id - b.id,
    )
  }
}

onMounted(load)
</script>

<style scoped>
.row {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 12px;
}
.mb {
  margin-bottom: 16px;
}
.cover {
  width: 64px;
  height: 64px;
  border-radius: 10px;
  overflow: hidden;
  background: #f1f5f9;
}
.cover.placeholder {
  display: flex;
  align-items: center;
  justify-content: center;
  font-size: 12px;
  color: #94a3b8;
}
.cover-edit {
  display: flex;
  align-items: center;
  gap: 12px;
}
.hidden-input {
  display: none;
}
</style>
