<template>
  <el-row :gutter="16">
    <el-col :span="6" v-for="item in cards" :key="item.label">
      <el-card shadow="hover" class="stat-card" @click="item.to && $router.push(item.to)">
        <div class="label">{{ item.label }}</div>
        <div class="value">{{ item.value }}</div>
        <div class="hint" v-if="item.hint">{{ item.hint }}</div>
      </el-card>
    </el-col>
  </el-row>

  <el-row :gutter="16" style="margin-top: 16px">
    <el-col :span="12">
      <el-card>
        <template #header>账号概览</template>
        <el-descriptions :column="2" border>
          <el-descriptions-item label="学生">{{ users.studentCount }}</el-descriptions-item>
          <el-descriptions-item label="老师">{{ users.teacherCount }}</el-descriptions-item>
          <el-descriptions-item label="启用中">{{ users.activeCount }}</el-descriptions-item>
          <el-descriptions-item label="已禁用">
            {{ users.total - users.activeCount }}
          </el-descriptions-item>
        </el-descriptions>
        <p class="note">数据来自服务器；登录身份为手机号，运营在此添加。</p>
      </el-card>
    </el-col>
    <el-col :span="12">
      <el-card>
        <template #header>词库与商城</template>
        <el-descriptions :column="2" border>
          <el-descriptions-item label="教材册数">{{ books.bookCount }}</el-descriptions-item>
          <el-descriptions-item label="单元数">{{ books.unitCount }}</el-descriptions-item>
          <el-descriptions-item label="词条数">{{ books.entryCount }}</el-descriptions-item>
          <el-descriptions-item label="礼品数">{{ mall.giftCount }}</el-descriptions-item>
        </el-descriptions>
        <p class="note">教材与商城数据来自服务器，与学生端 App 同步。</p>
      </el-card>
    </el-col>
  </el-row>
</template>

<script setup lang="ts">
import { computed, onMounted } from 'vue'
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
    label: '用户数',
    value: users.total,
    hint: `${users.studentCount} 学生 · ${users.teacherCount} 老师`,
    to: '/users',
  },
  {
    label: '教材册数',
    value: books.bookCount,
    hint: `${books.entryCount} 条词条`,
    to: '/books',
  },
  {
    label: '词条总数',
    value: books.entryCount,
    hint: `${books.unitCount} 个单元`,
    to: '/books',
  },
  {
    label: '待核销兑换',
    value: mall.pendingCount,
    hint: '线下礼品待领取',
    to: '/mall',
  },
])
</script>

<style scoped>
.stat-card {
  cursor: pointer;
}
.label {
  color: #909399;
  font-size: 13px;
}
.value {
  margin-top: 8px;
  font-size: 28px;
  font-weight: 700;
}
.hint {
  margin-top: 6px;
  color: #a8abb2;
  font-size: 12px;
}
.note {
  margin: 12px 0 0;
  color: #909399;
  font-size: 13px;
}
</style>
