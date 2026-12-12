<template>
  <el-card>
    <template #header>
      <div class="row">
        <span>AI 对话</span>
        <el-tag type="info" effect="plain">口语练习运营配置</el-tag>
      </div>
    </template>

    <div class="tabs-head">
      <el-tabs v-model="tab" class="tabs">
      <el-tab-pane label="话题分类" name="categories">
        <el-table :data="pagedCategories" stripe>
          <el-table-column prop="name" label="名称" min-width="140" />
          <el-table-column prop="sort_order" label="排序" width="90" />
          <el-table-column label="状态" width="90">
            <template #default="{ row }">
              <el-tag :type="row.is_active ? 'success' : 'info'" size="small">
                {{ row.is_active ? '启用' : '停用' }}
              </el-tag>
            </template>
          </el-table-column>
          <el-table-column label="操作" width="180" fixed="right">
            <template #default="{ row }">
              <el-button link type="primary" @click="openCategory(row)">编辑</el-button>
              <el-button link type="danger" @click="removeCategory(row)">删除</el-button>
            </template>
          </el-table-column>
        </el-table>
        <div class="pager">
          <el-pagination
            v-model:current-page="catPage"
            v-model:page-size="pageSize"
            layout="total, sizes, prev, pager, next"
            :total="categories.length"
            :page-sizes="[10, 20, 50]"
            background
          />
        </div>
      </el-tab-pane>

      <el-tab-pane label="话题" name="topics">
        <div class="filter-row">
          <el-select
            v-model="topicFilterCat"
            clearable
            placeholder="按分类筛选"
            style="width: 180px"
            @change="topicPage = 1"
          >
            <el-option
              v-for="c in categories"
              :key="c.id"
              :label="c.name"
              :value="c.id"
            />
          </el-select>
        </div>
        <el-table :data="pagedTopics" stripe>
          <el-table-column prop="title" label="标题" min-width="120" />
          <el-table-column prop="category_name" label="分类" width="120" />
          <el-table-column prop="focus_en" label="练习说明" min-width="180" />
          <el-table-column prop="sort_order" label="排序" width="80" />
          <el-table-column label="状态" width="80">
            <template #default="{ row }">
              <el-tag :type="row.is_active ? 'success' : 'info'" size="small">
                {{ row.is_active ? '启用' : '停用' }}
              </el-tag>
            </template>
          </el-table-column>
          <el-table-column label="操作" width="160" fixed="right">
            <template #default="{ row }">
              <el-button link type="primary" @click="openTopic(row)">编辑</el-button>
              <el-button link type="danger" @click="removeTopic(row)">删除</el-button>
            </template>
          </el-table-column>
        </el-table>
        <div class="pager">
          <el-pagination
            v-model:current-page="topicPage"
            v-model:page-size="pageSize"
            layout="total, sizes, prev, pager, next"
            :total="filteredTopics.length"
            :page-sizes="[10, 20, 50]"
            background
          />
        </div>
      </el-tab-pane>

      <el-tab-pane label="场景" name="scenes">
        <el-table :data="pagedScenes" stripe>
          <el-table-column prop="title" label="标题" min-width="110" />
          <el-table-column prop="ai_role" label="AI 角色" width="100" />
          <el-table-column prop="learner_role" label="学生角色" width="100" />
          <el-table-column prop="focus_en" label="情境说明" min-width="180" />
          <el-table-column label="状态" width="80">
            <template #default="{ row }">
              <el-tag :type="row.is_active ? 'success' : 'info'" size="small">
                {{ row.is_active ? '启用' : '停用' }}
              </el-tag>
            </template>
          </el-table-column>
          <el-table-column label="操作" width="160" fixed="right">
            <template #default="{ row }">
              <el-button link type="primary" @click="openScene(row)">编辑</el-button>
              <el-button link type="danger" @click="removeScene(row)">删除</el-button>
            </template>
          </el-table-column>
        </el-table>
        <div class="pager">
          <el-pagination
            v-model:current-page="scenePage"
            v-model:page-size="pageSize"
            layout="total, sizes, prev, pager, next"
            :total="scenes.length"
            :page-sizes="[10, 20, 50]"
            background
          />
        </div>
      </el-tab-pane>
      </el-tabs>
      <el-button
        v-if="tab === 'categories'"
        type="primary"
        class="tabs-action"
        @click="openCategory()"
      >
        添加分类
      </el-button>
      <el-button
        v-else-if="tab === 'topics'"
        type="primary"
        class="tabs-action"
        @click="openTopic()"
      >
        添加话题
      </el-button>
      <el-button
        v-else
        type="primary"
        class="tabs-action"
        @click="openScene()"
      >
        添加场景
      </el-button>
    </div>
  </el-card>

  <el-dialog
    v-model="catVisible"
    :title="catEditing ? '编辑分类' : '添加分类'"
    width="440px"
    destroy-on-close
  >
    <el-form :model="catForm" label-width="80px">
      <el-form-item label="名称" required>
        <el-input v-model="catForm.name" />
      </el-form-item>
      <el-form-item label="排序">
        <el-input-number v-model="catForm.sort_order" :step="10" />
      </el-form-item>
      <el-form-item label="启用">
        <el-switch v-model="catForm.is_active" />
      </el-form-item>
    </el-form>
    <template #footer>
      <el-button @click="catVisible = false">取消</el-button>
      <el-button type="primary" @click="saveCategory">保存</el-button>
    </template>
  </el-dialog>

  <el-dialog
    v-model="topicVisible"
    :title="topicEditing ? '编辑话题' : '添加话题'"
    width="520px"
    destroy-on-close
  >
    <el-form :model="topicForm" label-width="90px">
      <el-form-item label="标题" required>
        <el-input v-model="topicForm.title" placeholder="如：业余爱好" />
      </el-form-item>
      <el-form-item label="分类" required>
        <el-select v-model="topicForm.category_id" style="width: 100%">
          <el-option
            v-for="c in categories"
            :key="c.id"
            :label="c.name"
            :value="c.id"
          />
        </el-select>
      </el-form-item>
      <el-form-item label="练习说明">
        <el-input
          v-model="topicForm.focus_en"
          type="textarea"
          :rows="2"
          placeholder="中文即可，如：聊聊平时喜欢做什么"
        />
      </el-form-item>
      <el-form-item label="排序">
        <el-input-number v-model="topicForm.sort_order" :step="10" />
      </el-form-item>
      <el-form-item label="启用">
        <el-switch v-model="topicForm.is_active" />
      </el-form-item>
    </el-form>
    <template #footer>
      <el-button @click="topicVisible = false">取消</el-button>
      <el-button type="primary" @click="saveTopic">保存</el-button>
    </template>
  </el-dialog>

  <el-dialog
    v-model="sceneVisible"
    :title="sceneEditing ? '编辑场景' : '添加场景'"
    width="520px"
    destroy-on-close
  >
    <el-form :model="sceneForm" label-width="90px">
      <el-form-item label="标题" required>
        <el-input v-model="sceneForm.title" placeholder="如：打招呼" />
      </el-form-item>
      <el-form-item label="情境说明">
        <el-input
          v-model="sceneForm.focus_en"
          type="textarea"
          :rows="2"
          placeholder="中文即可，如：和新同学打招呼、简单寒暄"
        />
      </el-form-item>
      <el-form-item label="AI 角色">
        <el-input v-model="sceneForm.ai_role" placeholder="如：新同学" />
      </el-form-item>
      <el-form-item label="学生角色">
        <el-input v-model="sceneForm.learner_role" placeholder="如：我" />
      </el-form-item>
      <el-form-item label="排序">
        <el-input-number v-model="sceneForm.sort_order" :step="10" />
      </el-form-item>
      <el-form-item label="启用">
        <el-switch v-model="sceneForm.is_active" />
      </el-form-item>
    </el-form>
    <template #footer>
      <el-button @click="sceneVisible = false">取消</el-button>
      <el-button type="primary" @click="saveScene">保存</el-button>
    </template>
  </el-dialog>
</template>

<script setup lang="ts">
import { computed, onMounted, reactive, ref, watch } from 'vue'
import { ElMessage, ElMessageBox } from 'element-plus'
import { useAuthStore } from '../stores/auth'
import {
  createCategory,
  createScene,
  createTopic,
  deleteCategory,
  deleteScene,
  deleteTopic,
  fetchCategories,
  fetchScenes,
  fetchTopics,
  updateCategory,
  updateScene,
  updateTopic,
  type PracticeCategory,
  type PracticeScene,
  type PracticeTopic,
} from '../api/practice'

const auth = useAuthStore()
const tab = ref('categories')
const categories = ref<PracticeCategory[]>([])
const topics = ref<PracticeTopic[]>([])
const scenes = ref<PracticeScene[]>([])
const topicFilterCat = ref<number | undefined>()

const pageSize = ref(10)
const catPage = ref(1)
const topicPage = ref(1)
const scenePage = ref(1)

const filteredTopics = computed(() => {
  if (!topicFilterCat.value) return topics.value
  return topics.value.filter((t) => t.category_id === topicFilterCat.value)
})

function slicePage<T>(list: T[], page: number, size: number): T[] {
  const start = (page - 1) * size
  return list.slice(start, start + size)
}

const pagedCategories = computed(() =>
  slicePage(categories.value, catPage.value, pageSize.value),
)
const pagedTopics = computed(() =>
  slicePage(filteredTopics.value, topicPage.value, pageSize.value),
)
const pagedScenes = computed(() =>
  slicePage(scenes.value, scenePage.value, pageSize.value),
)

watch(tab, () => {
  // 切 Tab 时滚回顶部，减少高度变化带来的跳动感
  window.scrollTo({ top: 0, behavior: 'instant' in window ? 'instant' : 'auto' })
})

watch(pageSize, () => {
  catPage.value = 1
  topicPage.value = 1
  scenePage.value = 1
})

const catVisible = ref(false)
const catEditing = ref<PracticeCategory | null>(null)
const catForm = reactive({ name: '', sort_order: 0, is_active: true })

const topicVisible = ref(false)
const topicEditing = ref<PracticeTopic | null>(null)
const topicForm = reactive({
  title: '',
  category_id: 0,
  focus_en: '',
  sort_order: 0,
  is_active: true,
})

const sceneVisible = ref(false)
const sceneEditing = ref<PracticeScene | null>(null)
const sceneForm = reactive({
  title: '',
  focus_en: '',
  ai_role: '',
  learner_role: '',
  sort_order: 0,
  is_active: true,
})

async function loadAll() {
  const token = auth.state.token
  const [c, t, sc] = await Promise.all([
    fetchCategories(token),
    fetchTopics(token),
    fetchScenes(token),
  ])
  categories.value = c
  topics.value = t
  scenes.value = sc
}

function openCategory(row?: PracticeCategory) {
  catEditing.value = row ?? null
  catForm.name = row?.name ?? ''
  catForm.sort_order = row?.sort_order ?? (categories.value.length + 1) * 10
  catForm.is_active = row?.is_active ?? true
  catVisible.value = true
}

async function saveCategory() {
  try {
    if (!catForm.name.trim()) {
      ElMessage.warning('请填写名称')
      return
    }
    if (catEditing.value) {
      await updateCategory(auth.state.token, catEditing.value.id, { ...catForm })
    } else {
      await createCategory(auth.state.token, { ...catForm })
    }
    catVisible.value = false
    categories.value = await fetchCategories(auth.state.token)
    ElMessage.success('已保存')
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '保存失败')
  }
}

async function removeCategory(row: PracticeCategory) {
  await ElMessageBox.confirm(`删除分类「${row.name}」？`, '提示', { type: 'warning' })
  try {
    await deleteCategory(auth.state.token, row.id)
    categories.value = await fetchCategories(auth.state.token)
    ElMessage.success('已删除')
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '删除失败')
  }
}

function openTopic(row?: PracticeTopic) {
  topicEditing.value = row ?? null
  topicForm.title = row?.title ?? ''
  topicForm.category_id = row?.category_id ?? categories.value[0]?.id ?? 0
  topicForm.focus_en = row?.focus_en ?? ''
  topicForm.sort_order = row?.sort_order ?? (topics.value.length + 1) * 10
  topicForm.is_active = row?.is_active ?? true
  topicVisible.value = true
}

async function saveTopic() {
  try {
    if (!topicForm.title.trim() || !topicForm.category_id) {
      ElMessage.warning('请填写标题和分类')
      return
    }
    const payload = {
      title: topicForm.title.trim(),
      category_id: topicForm.category_id,
      focus_en: topicForm.focus_en.trim(),
      subtitle: topicForm.title.trim(),
      sort_order: topicForm.sort_order,
      is_active: topicForm.is_active,
    }
    if (topicEditing.value) {
      await updateTopic(auth.state.token, topicEditing.value.id, payload)
    } else {
      await createTopic(auth.state.token, payload)
    }
    topicVisible.value = false
    topics.value = await fetchTopics(auth.state.token)
    ElMessage.success('已保存')
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '保存失败')
  }
}

async function removeTopic(row: PracticeTopic) {
  await ElMessageBox.confirm(`删除话题「${row.title}」？`, '提示', { type: 'warning' })
  try {
    await deleteTopic(auth.state.token, row.id)
    topics.value = await fetchTopics(auth.state.token)
    ElMessage.success('已删除')
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '删除失败')
  }
}

function openScene(row?: PracticeScene) {
  sceneEditing.value = row ?? null
  sceneForm.title = row?.title ?? ''
  sceneForm.focus_en = row?.focus_en ?? ''
  sceneForm.ai_role = row?.ai_role ?? ''
  sceneForm.learner_role = row?.learner_role ?? ''
  sceneForm.sort_order = row?.sort_order ?? (scenes.value.length + 1) * 10
  sceneForm.is_active = row?.is_active ?? true
  sceneVisible.value = true
}

async function saveScene() {
  try {
    if (!sceneForm.title.trim()) {
      ElMessage.warning('请填写标题')
      return
    }
    const payload = {
      title: sceneForm.title.trim(),
      focus_en: sceneForm.focus_en.trim(),
      ai_role: sceneForm.ai_role.trim(),
      learner_role: sceneForm.learner_role.trim(),
      sort_order: sceneForm.sort_order,
      is_active: sceneForm.is_active,
    }
    if (sceneEditing.value) {
      await updateScene(auth.state.token, sceneEditing.value.id, payload)
    } else {
      await createScene(auth.state.token, payload)
    }
    sceneVisible.value = false
    scenes.value = await fetchScenes(auth.state.token)
    ElMessage.success('已保存')
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '保存失败')
  }
}

async function removeScene(row: PracticeScene) {
  await ElMessageBox.confirm(`删除场景「${row.title}」？`, '提示', { type: 'warning' })
  try {
    await deleteScene(auth.state.token, row.id)
    scenes.value = await fetchScenes(auth.state.token)
    ElMessage.success('已删除')
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '删除失败')
  }
}

onMounted(async () => {
  try {
    await loadAll()
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '加载失败')
  }
})
</script>

<style scoped>
.row {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 12px;
}
.tabs-head {
  position: relative;
}
.tabs :deep(.el-tabs__header) {
  margin-bottom: 8px;
  padding-right: 128px;
}
.tabs-action {
  position: absolute;
  top: 0;
  right: 0;
}
.filter-row {
  margin-bottom: 10px;
}
.pager {
  display: flex;
  justify-content: flex-end;
  margin-top: 16px;
}
</style>
