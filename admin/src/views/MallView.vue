<template>
  <el-card v-loading="mall.loading">
    <el-tabs v-model="tab">
      <el-tab-pane :label="`礼品上架 (${mall.giftCount})`" name="gifts">
        <div class="toolbar">
          <el-input
            v-model="giftKeyword"
            clearable
            placeholder="搜索礼品"
            style="width: 200px"
          />
          <el-button type="primary" style="margin-left: auto" @click="openGiftDialog()">
            上架礼品
          </el-button>
        </div>

        <el-table :data="pagedGiftRows" stripe>
          <el-table-column label="图标" width="88">
            <template #default="{ row }">
              <el-image
                v-if="row.iconUrl"
                :src="row.iconUrl"
                fit="cover"
                class="gift-icon"
                :preview-src-list="[row.iconUrl]"
                preview-teleported
              />
              <div v-else class="gift-icon placeholder">无图标</div>
            </template>
          </el-table-column>
          <el-table-column prop="title" label="名称" min-width="160" />
          <el-table-column prop="cost" label="积分" width="90" />
          <el-table-column prop="stock" label="库存" width="80" />
          <el-table-column label="状态" width="90">
            <template #default="{ row }">
              <el-tag :type="row.enabled ? 'success' : 'info'" size="small">
                {{ row.enabled ? '上架' : '下架' }}
              </el-tag>
            </template>
          </el-table-column>
          <el-table-column prop="description" label="说明" min-width="220" show-overflow-tooltip />
          <el-table-column label="操作" width="240" fixed="right">
            <template #default="{ row }">
              <el-button link type="primary" @click="openGiftDialog(row)">编辑</el-button>
              <el-button link type="primary" @click="pickIcon(row)">换图标</el-button>
              <el-button link type="warning" @click="toggleGift(row)">
                {{ row.enabled ? '下架' : '上架' }}
              </el-button>
              <el-button link type="danger" @click="onRemoveGift(row)">删除</el-button>
            </template>
          </el-table-column>
        </el-table>
        <div class="pager">
          <el-pagination
            v-model:current-page="giftPage"
            v-model:page-size="pageSize"
            layout="total, sizes, prev, pager, next"
            :total="giftRows.length"
            :page-sizes="[10, 20, 50]"
            background
          />
        </div>
      </el-tab-pane>

      <el-tab-pane :label="`兑换发放 (${mall.pendingCount} 待发放)`" name="orders">
        <div class="toolbar">
          <el-input
            v-model="orderKeyword"
            clearable
            placeholder="礼品 / 账号 / 昵称"
            style="width: 220px"
          />
          <el-select v-model="orderStatus" clearable placeholder="状态" style="width: 120px">
            <el-option label="待发放" value="pending" />
            <el-option label="已发放" value="verified" />
          </el-select>
          <el-button style="margin-left: auto" @click="refreshOrders">刷新订单</el-button>
        </div>

        <el-table :data="pagedOrderRows" stripe>
          <el-table-column label="学生" min-width="140">
            <template #default="{ row }">
              {{ row.nickname || row.username || '—' }}
              <span v-if="row.username" class="muted"> · {{ row.username }}</span>
              <el-tag v-if="row.userDeleted" type="info" size="small" style="margin-left: 6px">
                账号已删除
              </el-tag>
            </template>
          </el-table-column>
          <el-table-column prop="giftTitle" label="礼品" min-width="140" />
          <el-table-column prop="cost" label="积分" width="80" />
          <el-table-column label="状态" width="100">
            <template #default="{ row }">
              <el-tag :type="row.status === 'pending' ? 'warning' : 'success'" size="small">
                {{ row.status === 'pending' ? '待发放' : '已发放' }}
              </el-tag>
            </template>
          </el-table-column>
          <el-table-column label="时间" width="170">
            <template #default="{ row }">{{ formatTime(row.createdAt) }}</template>
          </el-table-column>
          <el-table-column label="操作" width="120" fixed="right">
            <template #default="{ row }">
              <el-button
                v-if="row.status === 'pending'"
                link
                type="primary"
                @click="onVerify(row)"
              >
                标记已发放
              </el-button>
              <span v-else class="muted">—</span>
            </template>
          </el-table-column>
        </el-table>
        <div class="pager">
          <el-pagination
            v-model:current-page="orderPage"
            v-model:page-size="pageSize"
            layout="total, sizes, prev, pager, next"
            :total="orderRows.length"
            :page-sizes="[10, 20, 50]"
            background
          />
        </div>
        <p class="muted-note">学生兑换后为「待发放」；后台标记发放后，学生 App 会同步为「已发放」。</p>
      </el-tab-pane>

      <el-tab-pane label="积分规则" name="rules">
        <el-form v-loading="rulesLoading" label-width="110px" class="rules-form">
          <el-form-item label="交作业积分">
            <el-input-number
              v-model="rulesForm.homeworkSubmitPoints"
              :min="0"
              :max="100"
              :step="1"
              step-strictly
            />
            <span class="unit">分 / 次</span>
          </el-form-item>
          <el-form-item>
            <el-button type="primary" :loading="rulesSaving" @click="saveRules">保存</el-button>
          </el-form-item>
        </el-form>
        <p class="muted-note">
          学生每份作业首次交卷时发放，撤回后再交不重复发；填 0 则交作业不加分。修改只影响之后交的作业。
        </p>
      </el-tab-pane>
    </el-tabs>
  </el-card>

  <input
    ref="fileInput"
    type="file"
    accept="image/jpeg,image/png,image/webp,image/gif"
    class="hidden-input"
    @change="onIconPicked"
  />

  <el-dialog
    v-model="giftDialogVisible"
    :title="editingGift ? '编辑礼品' : '上架礼品'"
    width="520px"
    destroy-on-close
  >
    <el-form :model="giftForm" label-width="90px">
      <el-form-item label="名称" required>
        <el-input v-model="giftForm.title" />
      </el-form-item>
      <el-form-item label="积分" required>
        <el-input-number v-model="giftForm.cost" :min="1" :step="10" />
      </el-form-item>
      <el-form-item label="库存">
        <el-input-number v-model="giftForm.stock" :min="0" />
      </el-form-item>
      <el-form-item label="说明">
        <el-input v-model="giftForm.description" type="textarea" :rows="3" />
      </el-form-item>
      <el-form-item v-if="editingGift" label="图标">
        <div class="icon-edit">
          <el-image
            v-if="editingGift.iconUrl"
            :src="editingGift.iconUrl"
            fit="cover"
            class="gift-icon"
          />
          <div v-else class="gift-icon placeholder">未上传</div>
          <div class="icon-actions">
            <el-button type="primary" plain @click="pickIcon(editingGift)">上传图标</el-button>
            <el-button
              v-if="editingGift.iconUrl"
              link
              type="danger"
              @click="clearIcon"
            >
              清除
            </el-button>
          </div>
        </div>
      </el-form-item>
      <el-alert
        v-else
        type="info"
        :closable="false"
        show-icon
        title="先保存礼品，再在列表或编辑里上传图标。"
      />
    </el-form>
    <template #footer>
      <el-button @click="giftDialogVisible = false">取消</el-button>
      <el-button type="primary" :loading="giftSaving" @click="saveGift">保存</el-button>
    </template>
  </el-dialog>
</template>

<script setup lang="ts">
import { computed, onMounted, reactive, ref, watch } from 'vue'
import { ElMessage, ElMessageBox } from 'element-plus'
import { fetchPointsSettings, updatePointsSettings } from '../api/points'
import { useAuthStore } from '../stores/auth'
import { useMallStore } from '../stores/mall'
import type { MallGift, MallOrder, OrderStatus } from '../types'

const mall = useMallStore()
const auth = useAuthStore()

const rulesLoading = ref(false)
const rulesSaving = ref(false)
const rulesForm = reactive({ homeworkSubmitPoints: 5 })

onMounted(async () => {
  try {
    await mall.fetchAll()
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '加载商城失败')
  }
  await loadRules()
})

async function loadRules() {
  if (!auth.state.token) return
  rulesLoading.value = true
  try {
    const s = await fetchPointsSettings(auth.state.token)
    rulesForm.homeworkSubmitPoints = s.homework_submit_points
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '加载积分规则失败')
  } finally {
    rulesLoading.value = false
  }
}

async function saveRules() {
  if (!auth.state.token) return
  const value = rulesForm.homeworkSubmitPoints
  if (value == null || Number.isNaN(value)) {
    ElMessage.warning('请填写交作业积分（0–100）')
    return
  }
  rulesSaving.value = true
  try {
    const s = await updatePointsSettings(auth.state.token, {
      homework_submit_points: Math.floor(value),
    })
    rulesForm.homeworkSubmitPoints = s.homework_submit_points
    ElMessage.success('积分规则已保存')
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '保存失败')
  } finally {
    rulesSaving.value = false
  }
}

const tab = ref('gifts')
const giftKeyword = ref('')
const orderKeyword = ref('')
const orderStatus = ref<OrderStatus | ''>('')
const giftSaving = ref(false)
const giftPage = ref(1)
const orderPage = ref(1)
const pageSize = ref(10)
const fileInput = ref<HTMLInputElement | null>(null)
const uploadTarget = ref<MallGift | null>(null)

const giftRows = computed(() =>
  mall.listGifts({ keyword: giftKeyword.value }),
)
const orderRows = computed(() =>
  mall.listOrders({ status: orderStatus.value, keyword: orderKeyword.value }),
)

const pagedGiftRows = computed(() => {
  const start = (giftPage.value - 1) * pageSize.value
  return giftRows.value.slice(start, start + pageSize.value)
})
const pagedOrderRows = computed(() => {
  const start = (orderPage.value - 1) * pageSize.value
  return orderRows.value.slice(start, start + pageSize.value)
})

watch([giftKeyword, pageSize], () => {
  giftPage.value = 1
})
watch([orderKeyword, orderStatus, pageSize], () => {
  orderPage.value = 1
})

const giftDialogVisible = ref(false)
const editingGift = ref<MallGift | null>(null)
const giftForm = reactive({
  title: '',
  cost: 100,
  stock: 50,
  description: '',
})

function openGiftDialog(gift?: MallGift) {
  editingGift.value = gift || null
  giftForm.title = gift?.title || ''
  giftForm.cost = gift?.cost ?? 100
  giftForm.stock = gift?.stock ?? 50
  giftForm.description = gift?.description || ''
  giftDialogVisible.value = true
}

async function saveGift() {
  giftSaving.value = true
  try {
    if (editingGift.value) {
      const updated = await mall.updateGift(editingGift.value.id, {
        title: giftForm.title,
        cost: giftForm.cost,
        kind: 'offline',
        stock: giftForm.stock,
        description: giftForm.description,
      })
      editingGift.value = updated
      ElMessage.success('礼品已更新')
    } else {
      await mall.addGift({
        title: giftForm.title,
        cost: giftForm.cost,
        kind: 'offline',
        stock: giftForm.stock,
        description: giftForm.description,
      })
      ElMessage.success('礼品已上架，可继续上传图标')
    }
    giftDialogVisible.value = false
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '保存失败')
  } finally {
    giftSaving.value = false
  }
}

function pickIcon(row: MallGift) {
  uploadTarget.value = row
  fileInput.value?.click()
}

async function onIconPicked(ev: Event) {
  const input = ev.target as HTMLInputElement
  const file = input.files?.[0]
  input.value = ''
  const target = uploadTarget.value
  uploadTarget.value = null
  if (!file || !target) return
  if (file.size > 5 * 1024 * 1024) {
    ElMessage.warning('图标不能超过 5MB')
    return
  }
  try {
    const updated = await mall.uploadIcon(target.id, file)
    if (editingGift.value?.id === updated.id) {
      editingGift.value = updated
    }
    ElMessage.success('图标已更新')
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '上传失败')
  }
}

async function clearIcon() {
  if (!editingGift.value) return
  try {
    await ElMessageBox.confirm('确定清除礼品图标？App 将回退到默认图标。', '确认', {
      type: 'warning',
      confirmButtonText: '清除',
      cancelButtonText: '取消',
    })
  } catch {
    return
  }
  try {
    const updated = await mall.updateGift(editingGift.value.id, { clearIcon: true })
    editingGift.value = updated
    ElMessage.success('已清除图标')
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '清除失败')
  }
}

async function toggleGift(row: MallGift) {
  try {
    await mall.updateGift(row.id, { enabled: !row.enabled })
    ElMessage.success(row.enabled ? '已下架' : '已上架')
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '操作失败')
  }
}

async function onRemoveGift(row: MallGift) {
  await ElMessageBox.confirm(`删除礼品「${row.title}」？`, '删除礼品', { type: 'warning' })
  try {
    await mall.removeGift(row.id)
    ElMessage.success('已删除')
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '删除失败')
  }
}

async function onVerify(row: MallOrder) {
  const who = row.nickname || row.username || '该学生'
  await ElMessageBox.confirm(
    `确认已向 ${who} 发放「${row.giftTitle}」？`,
    '标记已发放',
  )
  try {
    await mall.verifyOrder(row.id)
    ElMessage.success('已标记发放')
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '操作失败')
  }
}

async function refreshOrders() {
  try {
    await mall.fetchAll()
    ElMessage.success('已刷新')
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '刷新失败')
  }
}

function formatTime(iso: string) {
  try {
    return new Date(iso).toLocaleString('zh-CN', { hour12: false })
  } catch {
    return iso
  }
}
</script>

<style scoped>
.toolbar {
  display: flex;
  gap: 12px;
  margin-bottom: 16px;
  flex-wrap: wrap;
  align-items: center;
}
.muted {
  color: #c0c4cc;
}
.muted-note {
  margin-top: 12px;
  color: #909399;
  font-size: 13px;
}
.pager {
  display: flex;
  justify-content: flex-end;
  margin-top: 16px;
}
.gift-icon {
  width: 48px;
  height: 48px;
  border-radius: 10px;
  display: block;
}
.gift-icon.placeholder {
  display: flex;
  align-items: center;
  justify-content: center;
  background: #f2f3f5;
  color: #909399;
  font-size: 11px;
}
.icon-edit {
  display: flex;
  align-items: center;
  gap: 12px;
}
.icon-actions {
  display: flex;
  flex-direction: column;
  align-items: flex-start;
  gap: 4px;
}
.hidden-input {
  display: none;
}
.rules-form {
  max-width: 420px;
  padding-top: 8px;
}
.unit {
  margin-left: 10px;
  color: #606266;
}
</style>
