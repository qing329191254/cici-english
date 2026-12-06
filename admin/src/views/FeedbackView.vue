<template>
  <el-card v-loading="loading">
    <template #header>
      <span>意见反馈</span>
    </template>
    <el-table :data="pagedRows" stripe>
      <el-table-column label="用户" min-width="160">
        <template #default="{ row }">
          {{ row.nickname || row.username }} ({{ row.username }})
        </template>
      </el-table-column>
      <el-table-column prop="content" label="内容" min-width="320" show-overflow-tooltip />
      <el-table-column label="时间" width="180">
        <template #default="{ row }">{{ formatTime(row.createdAt) }}</template>
      </el-table-column>
    </el-table>
    <el-empty v-if="!loading && !rows.length" description="暂无反馈" />
    <div v-if="rows.length" class="pager">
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
</template>

<script setup lang="ts">
import { computed, onMounted, ref, watch } from 'vue'
import { ElMessage } from 'element-plus'
import { listFeedback, type FeedbackRow } from '../api/feedback'
import { useAuthStore } from '../stores/auth'

const auth = useAuthStore()
const rows = ref<FeedbackRow[]>([])
const loading = ref(false)
const page = ref(1)
const pageSize = ref(10)

const pagedRows = computed(() => {
  const start = (page.value - 1) * pageSize.value
  return rows.value.slice(start, start + pageSize.value)
})

watch(pageSize, () => {
  page.value = 1
})

function formatTime(iso: string) {
  try {
    return new Date(iso).toLocaleString('zh-CN', { hour12: false })
  } catch {
    return iso
  }
}

onMounted(async () => {
  if (!auth.state.token) return
  loading.value = true
  try {
    rows.value = await listFeedback(auth.state.token)
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '加载反馈失败')
  } finally {
    loading.value = false
  }
})
</script>

<style scoped>
.pager {
  display: flex;
  justify-content: flex-end;
  margin-top: 16px;
}
</style>
