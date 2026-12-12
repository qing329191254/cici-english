<template>
  <div class="dash">
    <HeroVisual>
      <div class="eyebrow">Cici English</div>
      <h2 class="hero-title">概览</h2>
    </HeroVisual>

    <div class="metrics panel">
      <button
        v-for="item in cards"
        :key="item.label"
        type="button"
        class="metric"
        @click="item.to && $router.push(item.to)"
      >
        <div class="k">{{ item.label }}</div>
        <div class="v">{{ item.value }}</div>
        <div class="h" :class="{ ok: item.ok }">{{ item.hint }}</div>
      </button>
    </div>

    <el-row :gutter="16">
      <el-col :span="12">
        <el-card shadow="never">
          <template #header>账号</template>
          <el-descriptions :column="2" border>
            <el-descriptions-item label="学生">{{ users.studentCount }}</el-descriptions-item>
            <el-descriptions-item label="老师">{{ users.teacherCount }}</el-descriptions-item>
            <el-descriptions-item label="启用中">{{ users.activeCount }}</el-descriptions-item>
            <el-descriptions-item label="已禁用">
              {{ users.total - users.activeCount }}
            </el-descriptions-item>
          </el-descriptions>
        </el-card>
      </el-col>
      <el-col :span="12">
        <el-card shadow="never">
          <template #header>内容</template>
          <el-descriptions :column="2" border>
            <el-descriptions-item label="教材册数">{{ books.bookCount }}</el-descriptions-item>
            <el-descriptions-item label="单元数">{{ books.unitCount }}</el-descriptions-item>
            <el-descriptions-item label="词条数">{{ books.entryCount }}</el-descriptions-item>
            <el-descriptions-item label="礼品数">{{ mall.giftCount }}</el-descriptions-item>
          </el-descriptions>
        </el-card>
      </el-col>
    </el-row>
  </div>
</template>

<script setup lang="ts">
import { computed, onMounted } from 'vue'
import HeroVisual from '../components/HeroVisual.vue'
import { useBooksStore } from '../stores/books'
import { useMallStore } from '../stores/mall'
import { useUsersStore } from '../stores/users'

const users = useUsersStore()
const books = useBooksStore()
const mall = useMallStore()

onMounted(() => {
  if (!users.loaded) void users.fetchAll().catch(() => undefined)
  if (!books.loaded) void books.fetchAll().catch(() => undefined)
  if (!mall.loaded) void mall.fetchAll().catch(() => undefined)
})

const cards = computed(() => [
  {
    label: '用户',
    value: users.total,
    hint: `启用 ${users.activeCount}`,
    ok: true,
    to: '/users',
  },
  {
    label: '教材',
    value: books.bookCount,
    hint: '册',
    to: '/books',
  },
  {
    label: '词条',
    value: books.entryCount,
    hint: `单元 ${books.unitCount}`,
    to: '/books',
  },
  {
    label: '待核销',
    value: mall.pendingCount,
    hint: '线下礼品',
    to: '/mall',
  },
])
</script>

<style scoped>
.dash {
  display: flex;
  flex-direction: column;
  gap: 18px;
}
.eyebrow {
  font-size: 11px;
  letter-spacing: 0.14em;
  text-transform: uppercase;
  opacity: 0.85;
  margin-bottom: 8px;
}
.hero-title {
  margin: 0;
  font-size: 30px;
  font-weight: 600;
  letter-spacing: -0.03em;
}
.panel {
  display: grid;
  grid-template-columns: repeat(4, minmax(0, 1fr));
  gap: 12px;
  background: transparent;
  border: 0;
  box-shadow: none;
  padding: 0;
  backdrop-filter: none;
  -webkit-backdrop-filter: none;
}
.metric {
  appearance: none;
  border: 1px solid rgba(255, 248, 240, 0.9);
  background: var(--cici-surface);
  backdrop-filter: blur(14px) saturate(1.05);
  -webkit-backdrop-filter: blur(14px) saturate(1.05);
  border-radius: var(--cici-radius);
  box-shadow: var(--cici-shadow);
  text-align: left;
  cursor: pointer;
  padding: 18px 20px 20px;
  color: inherit;
  font: inherit;
  transition: transform 0.15s ease, box-shadow 0.15s ease;
}
.metric:hover {
  transform: translateY(-1px);
  box-shadow: 0 16px 36px rgba(120, 70, 30, 0.1);
}
.metric:hover .v {
  color: var(--el-color-primary);
}
.k {
  font-size: 12px;
  color: var(--cici-muted);
  margin-bottom: 10px;
}
.v {
  font-family: 'IBM Plex Mono', monospace;
  font-size: 28px;
  font-weight: 500;
  letter-spacing: -0.03em;
  line-height: 1;
  transition: opacity 0.15s ease;
}
.h {
  margin-top: 8px;
  font-size: 12px;
  color: var(--cici-muted);
}
.h.ok {
  color: var(--cici-blue);
}
@media (max-width: 900px) {
  .panel {
    grid-template-columns: 1fr 1fr;
  }
  .hero-title {
    font-size: 24px;
  }
}
</style>
