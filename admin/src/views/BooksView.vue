<template>
  <div class="books" v-loading="books.loading">
    <aside class="nav-pane">
      <div class="nav-head">
        <span class="nav-title">教材</span>
        <el-button type="primary" size="small" @click="openBookDialog()">新建</el-button>
      </div>
      <el-tree
        v-if="treeData.length"
        ref="bookTreeRef"
        class="book-tree"
        :data="treeData"
        node-key="key"
        highlight-current
        draggable
        :allow-drop="allowTreeDrop"
        :default-expanded-keys="expandedKeys"
        :expand-on-click-node="false"
        @node-click="onTreeClick"
        @node-expand="onNodeExpand"
        @node-collapse="onNodeCollapse"
        @node-drop="onTreeDrop"
      >
        <template #default="{ data }">
          <div class="tree-node" :class="data.type">
            <span class="tree-label" :title="data.label">{{ data.label }}</span>
            <span class="tree-meta">{{ data.meta }}</span>
          </div>
        </template>
      </el-tree>
      <el-empty v-else description="暂无教材" :image-size="56" />
    </aside>

    <section class="workspace" v-if="activeBook">
      <header class="workspace-head">
        <div class="crumb">
          <div class="crumb-main">
            <strong>{{ activeBook.title }}</strong>
            <el-tag size="small" effect="plain">{{ activeBook.series }}</el-tag>
          </div>
          <div class="crumb-sub" v-if="activeUnit">
            {{ activeUnit.title }}
            <span class="dot">·</span>
            {{ filteredEntries.length }} 条
            <template v-if="activeBook.subtitle">
              <span class="dot">·</span>
              {{ activeBook.subtitle }}
            </template>
          </div>
        </div>
        <div class="actions">
          <el-button size="small" @click="onAddUnit">加单元</el-button>
          <el-button size="small" :disabled="!activeUnit" @click="onRenameUnit">改名</el-button>
          <el-button size="small" type="danger" plain :disabled="!activeUnit" @click="onRemoveUnit">
            删单元
          </el-button>
          <el-divider direction="vertical" />
          <el-button size="small" @click="openBookDialog(activeBook)">编辑书册</el-button>
          <el-button size="small" type="danger" plain @click="onRemoveBook">删除书册</el-button>
        </div>
      </header>

      <div class="entry-toolbar">
        <el-button type="primary" :disabled="!activeUnit" @click="openEntryDialog()">添加词条</el-button>
        <el-button @click="openImportDialog">导入</el-button>
        <el-button
          :disabled="!activeUnit"
          :loading="fillingExamples"
          @click="onFillExamples"
        >
          补全例句
        </el-button>
        <el-button
          v-if="latestUndoBatch"
          type="warning"
          plain
          :loading="undoing"
          @click="onUndoImport"
        >
          撤销上次导入
        </el-button>
        <el-input
          v-model="entryKeyword"
          clearable
          placeholder="筛选英文 / 释义"
          class="entry-search"
        />
      </div>

      <template v-if="activeUnit">
        <el-table
          :data="pagedEntries"
          stripe
          height="calc(100vh - 310px)"
          empty-text="该单元暂无词条"
        >
          <el-table-column label="图" width="64">
            <template #default="{ row }">
              <img
                v-if="row.imageUrl"
                :src="row.imageUrl"
                alt=""
                class="entry-thumb"
              />
              <span v-else class="muted">—</span>
            </template>
          </el-table-column>
          <el-table-column prop="en" label="英文" min-width="120" />
          <el-table-column prop="zh" label="释义" min-width="120" />
          <el-table-column label="类型" width="90">
            <template #default="{ row }">
              {{ kindLabel(row.kind) }}
            </template>
          </el-table-column>
          <el-table-column prop="ipaUk" label="英式音标" min-width="110" />
          <el-table-column prop="ipaUs" label="美式音标" min-width="110" />
          <el-table-column prop="exampleEn" label="例句" min-width="180" show-overflow-tooltip />
          <el-table-column label="操作" width="140" fixed="right">
            <template #default="{ row }">
              <el-button link type="primary" @click="openEntryDialog(row)">编辑</el-button>
              <el-button link type="danger" @click="onRemoveEntry(row)">删除</el-button>
            </template>
          </el-table-column>
        </el-table>
        <div class="pager">
          <el-pagination
            v-model:current-page="entryPage"
            v-model:page-size="entryPageSize"
            layout="total, sizes, prev, pager, next"
            :total="filteredEntries.length"
            :page-sizes="[10, 20, 50, 100]"
            background
          />
        </div>
      </template>
      <el-empty v-else description="请在左侧选择单元，或先加单元" :image-size="72" />
    </section>

    <section v-else class="workspace workspace--empty">
      <el-empty description="选择左侧教材或单元开始管理" />
    </section>
  </div>

  <el-dialog v-model="bookDialogVisible" :title="editingBook ? '编辑教材' : '新建教材'" width="440px">
    <el-form :model="bookForm" label-width="80px">
      <el-form-item label="书名" required>
        <el-input v-model="bookForm.title" />
      </el-form-item>
      <el-form-item label="系列">
        <el-input v-model="bookForm.series" placeholder="如 鲁科版 / 新概念" />
      </el-form-item>
      <el-form-item label="说明">
        <el-input v-model="bookForm.subtitle" />
      </el-form-item>
    </el-form>
    <template #footer>
      <el-button @click="bookDialogVisible = false">取消</el-button>
      <el-button type="primary" @click="saveBook">保存</el-button>
    </template>
  </el-dialog>

  <el-dialog v-model="entryDialogVisible" :title="editingEntry ? '编辑词条' : '添加词条'" width="560px">
    <el-form :model="entryForm" label-width="90px">
      <el-form-item label="英文" required>
        <el-input v-model="entryForm.en" />
      </el-form-item>
      <el-form-item label="释义" required>
        <el-input v-model="entryForm.zh" />
      </el-form-item>
      <el-form-item label="类型">
        <el-radio-group v-model="entryForm.kind">
          <el-radio value="word">单词</el-radio>
          <el-radio value="phrase">短语</el-radio>
          <el-radio value="sentence">句子</el-radio>
        </el-radio-group>
      </el-form-item>
      <el-form-item label="英式音标">
        <el-input v-model="entryForm.ipaUk" />
      </el-form-item>
      <el-form-item label="美式音标">
        <el-input v-model="entryForm.ipaUs" />
      </el-form-item>
      <el-form-item label="例句英文">
        <el-input v-model="entryForm.exampleEn" type="textarea" :rows="2" />
      </el-form-item>
      <el-form-item label="例句中文">
        <el-input v-model="entryForm.exampleZh" type="textarea" :rows="2" />
      </el-form-item>
      <el-form-item v-if="editingEntry" label=" ">
        <el-button :loading="fillingOneExample" @click="onGenerateOneExample">AI 生成例句</el-button>
      </el-form-item>
    </el-form>
    <template #footer>
      <el-button @click="entryDialogVisible = false">取消</el-button>
      <el-button type="primary" @click="saveEntry">保存</el-button>
    </template>
  </el-dialog>

  <el-dialog v-model="importVisible" title="导入教材内容" width="720px">
    <el-form label-width="108px">
      <el-form-item label="格式">
        <el-radio-group v-model="importFormat">
          <el-radio value="auto">自动识别</el-radio>
          <el-radio value="word_list">单词表</el-radio>
          <el-radio value="lesson_dialog">课文翻译</el-radio>
          <el-radio value="recite_list">背诵清单</el-radio>
          <el-radio value="exam_list">考点清单</el-radio>
          <el-radio value="csv">CSV</el-radio>
          <el-radio value="flashcard_xlsx">闪卡 Excel</el-radio>
        </el-radio-group>
      </el-form-item>
      <el-form-item label="写入到">
        <el-radio-group v-model="importDestination">
          <el-radio value="new_book">新建教材（推荐，默认用文件名）</el-radio>
          <el-radio value="existing_book">当前教材</el-radio>
        </el-radio-group>
      </el-form-item>
      <el-form-item v-if="importDestination === 'new_book'" label="教材名">
        <el-input v-model="importBookTitle" placeholder="默认使用原文件名" />
      </el-form-item>
      <el-form-item v-if="importDestination === 'new_book'" label="系列">
        <el-input v-model="importSeries" placeholder="如 鲁科版" />
      </el-form-item>
      <el-form-item label="单元方式">
        <el-radio-group v-model="importTarget" :disabled="importDestination === 'new_book'">
          <el-radio value="split_units">按单元自动拆分</el-radio>
          <el-radio value="current_unit">全部进当前单元</el-radio>
        </el-radio-group>
      </el-form-item>
      <el-form-item label="冲突策略">
        <el-radio-group v-model="importStrategy">
          <el-radio value="overwrite_units">覆盖同名单元</el-radio>
          <el-radio value="skip_existing">跳过已有英文</el-radio>
          <el-radio value="append">直接追加</el-radio>
        </el-radio-group>
      </el-form-item>
      <el-form-item label="自动例句">
        <el-switch v-model="importFillExamples" />
        <span class="muted" style="margin-left: 10px">
          仅为单词/短语用 AI 补例句（句子/句型跳过），导入后仍可改
        </span>
      </el-form-item>
    </el-form>
    <p class="muted" style="margin: 0 0 10px">
      先预览再写入。新建教材可避免导错书；导错后 30 分钟内可撤销本次导入。开启自动例句时导入会更慢。
      闪卡 Excel 会自动补全中文释义，预览里能看到补出的中文；有嵌入图才上传图片，页码列忽略。
    </p>
    <el-input
      v-if="importFormat !== 'flashcard_xlsx'"
      v-model="importText"
      type="textarea"
      :rows="7"
      :placeholder="importPlaceholder"
    />
    <div style="margin-top: 12px">
      <input
        ref="fileInput"
        type="file"
        accept=".docx,.csv,.txt,.xlsx,text/csv,text/plain,application/vnd.openxmlformats-officedocument.wordprocessingml.document,application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
        @change="onFile"
      />
      <span v-if="importFile" class="muted" style="margin-left: 8px">
        已选：{{ importFile.name }}
      </span>
    </div>

    <div v-if="importPreview" class="import-preview">
      <div class="import-preview__title">
        预览：{{ importPreview.entry_count }} 条 / {{ importPreview.unit_count }} 个单元
        <span v-if="importPreview.conflict_unit_count" class="warn">
          · {{ importPreview.conflict_unit_count }} 个单元已有内容
        </span>
      </div>
      <div v-if="importPreview.warning" class="warn">{{ importPreview.warning }}</div>
      <el-table :data="importPreview.units" size="small" max-height="280">
        <el-table-column prop="title" label="单元" min-width="140" />
        <el-table-column prop="incoming_count" label="本次" width="70" />
        <el-table-column prop="existing_count" label="已有" width="70" />
        <el-table-column label="示例" min-width="240">
          <template #default="{ row }">
            {{ previewSampleText(row) }}
          </template>
        </el-table-column>
      </el-table>
    </div>

    <template #footer>
      <el-button @click="importVisible = false">取消</el-button>
      <el-button :loading="previewing" @click="doPreview">预览</el-button>
      <el-button type="primary" :loading="importing" @click="doImport">确认导入</el-button>
    </template>
  </el-dialog>
</template>

<script setup lang="ts">
import { computed, nextTick, onMounted, reactive, ref, watch } from 'vue'
import { ElMessage, ElMessageBox } from 'element-plus'
import type { ElTree } from 'element-plus'
import { useBooksStore } from '../stores/books'
import type { Textbook, WordEntry, WordKind } from '../types'
import type {
  BookImportBatch,
  BookImportDestination,
  BookImportFormat,
  BookImportPreview,
  BookImportUnitPreview,
  BookImportStrategy,
  BookImportTarget,
} from '../api/books'

const books = useBooksStore()

const activeBookId = ref<number | ''>('')
const activeUnitId = ref<number | ''>('')
const entryKeyword = ref('')

const activeBook = computed(() =>
  activeBookId.value === '' ? undefined : books.getBook(activeBookId.value),
)
const activeUnit = computed(() =>
  activeBook.value?.units.find((u) => u.id === activeUnitId.value),
)

onMounted(async () => {
  try {
    await books.fetchAll()
    const first = books.books[0]
    if (first) {
      activeBookId.value = first.id
      activeUnitId.value = first.units[0]?.id ?? ''
    }
    await refreshUndoBatch()
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '加载教材失败')
  }
})

watch(
  () => books.books.length,
  () => {
    if (activeBookId.value === '' && books.books[0]) {
      activeBookId.value = books.books[0].id
      activeUnitId.value = books.books[0].units[0]?.id ?? ''
    }
  },
)

watch(
  () => activeBook.value?.id,
  (id) => {
    if (!id) return
    const book = books.getBook(id)
    if (book && !book.units.some((u) => u.id === activeUnitId.value)) {
      activeUnitId.value = book.units[0]?.id || ''
    }
  },
)

const entryPage = ref(1)
const entryPageSize = ref(20)

const filteredEntries = computed(() => {
  const list = activeUnit.value?.entries || []
  const kw = entryKeyword.value.trim().toLowerCase()
  if (!kw) return list
  return list.filter(
    (e) => e.en.toLowerCase().includes(kw) || e.zh.toLowerCase().includes(kw),
  )
})

const pagedEntries = computed(() => {
  const start = (entryPage.value - 1) * entryPageSize.value
  return filteredEntries.value.slice(start, start + entryPageSize.value)
})

watch([entryKeyword, entryPageSize, () => activeUnitId.value], () => {
  entryPage.value = 1
})

function unitEntryCount(b: Textbook) {
  return b.units.reduce((s, u) => s + u.entries.length, 0)
}

type TreeNode = {
  key: string
  type: 'book' | 'unit'
  bookId: number
  unitId?: number
  label: string
  meta: string
  children?: TreeNode[]
}

const TREE_EXPAND_KEY = 'cici_admin_books_tree_expanded'

function loadExpandedKeys(): string[] {
  try {
    const raw = localStorage.getItem(TREE_EXPAND_KEY)
    const parsed = raw ? JSON.parse(raw) : []
    return Array.isArray(parsed) ? parsed.filter((x) => typeof x === 'string') : []
  } catch {
    return []
  }
}

const expandedKeys = ref<string[]>(loadExpandedKeys())

function persistExpandedKeys() {
  localStorage.setItem(TREE_EXPAND_KEY, JSON.stringify(expandedKeys.value))
}

function onNodeExpand(data: TreeNode) {
  if (!expandedKeys.value.includes(data.key)) {
    expandedKeys.value = [...expandedKeys.value, data.key]
    persistExpandedKeys()
  }
}

function onNodeCollapse(data: TreeNode) {
  expandedKeys.value = expandedKeys.value.filter((k) => k !== data.key)
  persistExpandedKeys()
}

async function restoreExpandedKeys() {
  await nextTick()
  const tree = bookTreeRef.value
  if (!tree) return
  for (const key of expandedKeys.value) {
    const node = tree.getNode(key)
    if (node && !node.expanded) {
      node.expand(undefined, false)
    }
  }
}

const treeData = computed<TreeNode[]>(() =>
  books.books.map((b) => ({
    key: `b-${b.id}`,
    type: 'book',
    bookId: b.id,
    label: b.title,
    meta: `${b.series} · ${unitEntryCount(b)}`,
    children: b.units.map((u) => ({
      key: `u-${b.id}-${u.id}`,
      type: 'unit' as const,
      bookId: b.id,
      unitId: u.id,
      label: u.title,
      meta: String(u.entries.length),
    })),
  })),
)

const currentTreeKey = computed(() => {
  if (activeUnitId.value !== '' && activeBookId.value !== '') {
    return `u-${activeBookId.value}-${activeUnitId.value}`
  }
  if (activeBookId.value !== '') return `b-${activeBookId.value}`
  return ''
})

/** 教材未展开时只高亮书册节点，避免 setCurrentKey 自动撑开父节点。 */
const treeHighlightKey = computed(() => {
  const key = currentTreeKey.value
  if (!key.startsWith('u-') || activeBookId.value === '') return key
  const bookKey = `b-${activeBookId.value}`
  return expandedKeys.value.includes(bookKey) ? key : bookKey
})

const bookTreeRef = ref<InstanceType<typeof ElTree>>()

watch(
  treeHighlightKey,
  async (key) => {
    await nextTick()
    bookTreeRef.value?.setCurrentKey(key || undefined)
  },
  { immediate: true },
)

watch(
  () => books.books.map((b) => `${b.id}:${b.units.map((u) => u.id).join(',')}`).join('|'),
  () => {
    void restoreExpandedKeys()
  },
)

function kindLabel(kind: WordKind) {
  return kind === 'phrase' ? '短语' : kind === 'sentence' ? '句子' : '单词'
}

function onTreeClick(data: TreeNode) {
  activeBookId.value = data.bookId
  if (data.type === 'unit' && data.unitId != null) {
    activeUnitId.value = data.unitId
    return
  }
  const book = books.getBook(data.bookId)
  activeUnitId.value = book?.units[0]?.id ?? ''
}

function allowTreeDrop(draggingNode: { data: TreeNode }, dropNode: { data: TreeNode }, type: 'prev' | 'inner' | 'next') {
  const drag = draggingNode.data
  const drop = dropNode.data
  if (type === 'inner') return false
  if (drag.type === 'book') return drop.type === 'book'
  return (
    drag.type === 'unit' &&
    drop.type === 'unit' &&
    drag.bookId === drop.bookId &&
    drag.unitId != null &&
    drop.unitId != null
  )
}

function reorderIds(
  ids: number[],
  fromId: number,
  toId: number,
  dropType: 'before' | 'after',
) {
  const from = ids.indexOf(fromId)
  if (from < 0) return ids
  const next = ids.filter((id) => id !== fromId)
  let to = next.indexOf(toId)
  if (to < 0) return ids
  if (dropType === 'after') to += 1
  next.splice(to, 0, fromId)
  return next
}

async function onTreeDrop(
  draggingNode: { data: TreeNode },
  dropNode: { data: TreeNode },
  dropType: 'before' | 'after' | 'inner',
) {
  if (dropType === 'inner') return
  const drag = draggingNode.data
  const drop = dropNode.data
  try {
    if (drag.type === 'book' && drop.type === 'book') {
      const next = reorderIds(
        books.books.map((b) => b.id),
        drag.bookId,
        drop.bookId,
        dropType,
      )
      await books.reorderBooks(next)
      return
    }
    if (
      drag.type === 'unit' &&
      drop.type === 'unit' &&
      drag.unitId != null &&
      drop.unitId != null &&
      drag.bookId === drop.bookId
    ) {
      const units = books.getBook(drag.bookId)?.units ?? []
      const next = reorderIds(
        units.map((u) => u.id),
        drag.unitId,
        drop.unitId,
        dropType,
      )
      await books.reorderUnits(drag.bookId, next)
    }
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '调整顺序失败')
    await books.fetchAll()
  }
}

const bookDialogVisible = ref(false)
const editingBook = ref<Textbook | null>(null)
const bookForm = reactive({ title: '', series: '', subtitle: '' })

function openBookDialog(book?: Textbook) {
  editingBook.value = book || null
  bookForm.title = book?.title || ''
  bookForm.series = book?.series || '机构自编'
  bookForm.subtitle = book?.subtitle || ''
  bookDialogVisible.value = true
}

async function saveBook() {
  try {
    if (editingBook.value) {
      await books.updateBook(editingBook.value.id, { ...bookForm })
      ElMessage.success('教材已更新')
    } else {
      const book = await books.addBook({ ...bookForm })
      activeBookId.value = book.id
      activeUnitId.value = book.units[0]?.id ?? ''
      ElMessage.success('教材已创建')
    }
    bookDialogVisible.value = false
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '保存失败')
  }
}

async function onRemoveBook() {
  if (!activeBook.value) return
  await ElMessageBox.confirm(`删除教材「${activeBook.value.title}」及全部词条？`, '删除教材', {
    type: 'warning',
  })
  const id = activeBook.value.id
  try {
    await books.removeBook(id)
    activeBookId.value = books.books[0]?.id ?? ''
    activeUnitId.value = books.books[0]?.units[0]?.id ?? ''
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '删除失败')
    return
  }
  ElMessage.success('已删除')
}

async function onAddUnit() {
  if (!activeBook.value) return
  const { value } = await ElMessageBox.prompt('单元名称', '添加单元', {
    inputValue: `Unit ${activeBook.value.units.length + 1}`,
  })
  try {
    const unit = await books.addUnit(activeBook.value.id, value)
    activeUnitId.value = unit.id
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '添加失败')
  }
}

async function onRenameUnit() {
  if (!activeBook.value || !activeUnit.value) return
  const { value } = await ElMessageBox.prompt('单元名称', '重命名单元', {
    inputValue: activeUnit.value.title,
  })
  try {
    await books.renameUnit(activeBook.value.id, activeUnit.value.id, value)
    ElMessage.success('已重命名')
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '重命名失败')
  }
}

async function onRemoveUnit() {
  if (!activeBook.value || !activeUnit.value) return
  try {
    await ElMessageBox.confirm(`删除单元「${activeUnit.value.title}」？`, '删除单元', {
      type: 'warning',
    })
    await books.removeUnit(activeBook.value.id, activeUnit.value.id)
    const book = books.getBook(activeBook.value.id)
    activeUnitId.value = book?.units[0]?.id ?? ''
    ElMessage.success('已删除单元')
  } catch (e) {
    if (e === 'cancel' || e === 'close') return
    ElMessage.error(e instanceof Error ? e.message : '删除失败')
  }
}

const entryDialogVisible = ref(false)
const editingEntry = ref<WordEntry | null>(null)
const entryForm = reactive({
  en: '',
  zh: '',
  kind: 'word' as WordKind,
  ipaUk: '',
  ipaUs: '',
  exampleEn: '',
  exampleZh: '',
})

function openEntryDialog(entry?: WordEntry) {
  editingEntry.value = entry || null
  entryForm.en = entry?.en || ''
  entryForm.zh = entry?.zh || ''
  entryForm.kind = entry?.kind || 'word'
  entryForm.ipaUk = entry?.ipaUk || ''
  entryForm.ipaUs = entry?.ipaUs || ''
  entryForm.exampleEn = entry?.exampleEn || ''
  entryForm.exampleZh = entry?.exampleZh || ''
  entryDialogVisible.value = true
}

async function saveEntry() {
  if (!activeBook.value || !activeUnit.value) return
  try {
    if (editingEntry.value) {
      await books.updateEntry(activeBook.value.id, activeUnit.value.id, editingEntry.value.id, {
        ...entryForm,
      })
      ElMessage.success('词条已更新')
    } else {
      await books.addEntry(activeBook.value.id, activeUnit.value.id, { ...entryForm })
      ElMessage.success('词条已添加')
    }
    entryDialogVisible.value = false
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '保存失败')
  }
}

async function onRemoveEntry(row: WordEntry) {
  if (!activeBook.value || !activeUnit.value) return
  await ElMessageBox.confirm(`删除词条「${row.en}」？`, '删除词条')
  try {
    await books.removeEntry(activeBook.value.id, activeUnit.value.id, row.id)
    ElMessage.success('已删除')
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '删除失败')
  }
}

const fillingExamples = ref(false)
const fillingOneExample = ref(false)

async function onFillExamples() {
  if (!activeBook.value || !activeUnit.value) return
  const missing = activeUnit.value.entries.filter((e) => !e.exampleEn?.trim()).length
  if (!missing) {
    ElMessage.info('当前单元没有缺例句的词条')
    return
  }
  try {
    await ElMessageBox.confirm(
      `将为当前单元约 ${missing} 条单词/短语自动补例句（已有例句会跳过）。可能需要一两分钟。`,
      '补全例句',
    )
  } catch {
    return
  }
  fillingExamples.value = true
  try {
    const result = await books.fillExamples(activeBook.value.id, activeUnit.value.id)
    ElMessage.success(
      `已补全 ${result.filled} 条` +
        (result.failed ? `，失败 ${result.failed} 条` : '') +
        (result.skipped ? `，跳过 ${result.skipped} 条` : ''),
    )
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '补全例句失败')
  } finally {
    fillingExamples.value = false
  }
}

async function onGenerateOneExample() {
  if (!activeBook.value || !activeUnit.value || !editingEntry.value) return
  fillingOneExample.value = true
  try {
    const result = await books.fillExamples(activeBook.value.id, activeUnit.value.id, {
      entryIds: [editingEntry.value.id],
      overwrite: true,
    })
    if (!result.filled) {
      ElMessage.warning(result.failed ? '生成失败，请稍后重试' : '该词条不需要自动例句（句子类会跳过）')
      return
    }
    const updated = books
      .getBook(activeBook.value.id)
      ?.units.find((u) => u.id === activeUnit.value?.id)
      ?.entries.find((e) => e.id === editingEntry.value?.id)
    if (updated) {
      entryForm.exampleEn = updated.exampleEn || ''
      entryForm.exampleZh = updated.exampleZh || ''
      editingEntry.value = updated
    }
    ElMessage.success('例句已生成并写入，可继续改后保存')
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '生成失败')
  } finally {
    fillingOneExample.value = false
  }
}

const importVisible = ref(false)
const importText = ref('')
const importFile = ref<File | null>(null)
const importFormat = ref<BookImportFormat>('auto')
const importDestination = ref<BookImportDestination>('new_book')
const importStrategy = ref<BookImportStrategy>('overwrite_units')
const importTarget = ref<BookImportTarget>('split_units')
const importFillExamples = ref(true)
const importBookTitle = ref('')
const importSeries = ref('鲁科版')
const importPreview = ref<BookImportPreview | null>(null)
const importing = ref(false)
const previewing = ref(false)
const undoing = ref(false)
const latestUndoBatch = ref<BookImportBatch | null>(null)
const fileInput = ref<HTMLInputElement | null>(null)

function previewSampleText(row: BookImportUnitPreview) {
  const items = row.sample_items || []
  if (items.length) {
    return items
      .map((item) => (item.zh ? `${item.en} ${item.zh}` : item.en))
      .join(' / ')
  }
  return (row.sample_ens || []).join(' / ')
}

const importPlaceholder = computed(() => {
  if (importFormat.value === 'lesson_dialog') {
    return 'Unit 1 Greetings\nLi Ming: Hello!\nLi Ming：你好！'
  }
  if (importFormat.value === 'word_list') {
    return 'Unit 1\n1.hello /həˈləʊ/  1. 你好\n2.How are you?  2. 你好吗？'
  }
  if (importFormat.value === 'recite_list') {
    return '必背单词\nfull /fʊl/ adj. 完整的；满的\n核心短语\n交朋友 make friends'
  }
  if (importFormat.value === 'exam_list') {
    return '名词：husband, wife\n短语\nplay chess, have fun\n句型\n1.They have fun every day.'
  }
  if (importFormat.value === 'flashcard_xlsx') {
    return '请上传闪卡 .xlsx（列：图片 / 英文 / 页码可忽略）'
  }
  return 'en,zh,ipaUk,ipaUs,exampleEn,exampleZh,kind\nhello,你好,/həˈləʊ/,/həˈloʊ/,,,word'
})

watch(importDestination, (dest) => {
  if (dest === 'new_book') importTarget.value = 'split_units'
})

watch(importFormat, (fmt) => {
  if (fmt === 'flashcard_xlsx') {
    importFillExamples.value = true
    importText.value = ''
  }
})

async function refreshUndoBatch() {
  try {
    const rows = await books.recentImportBatches(8)
    latestUndoBatch.value = rows.find((r) => r.can_undo) || null
  } catch {
    latestUndoBatch.value = null
  }
}

function openImportDialog() {
  importText.value = ''
  importFile.value = null
  importFormat.value = 'auto'
  importDestination.value = activeBook.value ? 'existing_book' : 'new_book'
  importStrategy.value = 'overwrite_units'
  importTarget.value = 'split_units'
  importFillExamples.value = true
  importBookTitle.value = ''
  importSeries.value = '鲁科版'
  importPreview.value = null
  if (fileInput.value) fileInput.value.value = ''
  importVisible.value = true
}

function onFile(e: Event) {
  const input = e.target as HTMLInputElement
  const file = input.files?.[0]
  if (!file) return
  importFile.value = file
  importPreview.value = null
  const stem = file.name.replace(/\.[^.]+$/, '')
  if (!importBookTitle.value.trim()) importBookTitle.value = stem
  const lower = file.name.toLowerCase()
  if (lower.endsWith('.xlsx') || lower.endsWith('.xlsm')) {
    importText.value = ''
    if (importFormat.value === 'auto' || file.name.includes('闪卡')) {
      importFormat.value = 'flashcard_xlsx'
      importFillExamples.value = true
    }
    return
  }
  if (lower.endsWith('.docx')) {
    importText.value = ''
    if (importFormat.value === 'auto') {
      if (file.name.includes('课文') || file.name.includes('翻译')) {
        importFormat.value = 'lesson_dialog'
      }
    }
    return
  }
  const reader = new FileReader()
  reader.onload = () => {
    importText.value = String(reader.result || '')
  }
  reader.readAsText(file, 'utf-8')
}

async function doPreview() {
  if (importFormat.value === 'flashcard_xlsx' && !importFile.value) {
    ElMessage.warning('请上传闪卡 Excel 文件')
    return
  }
  if (!importFile.value && !importText.value.trim()) {
    ElMessage.warning('请上传文件或粘贴文本')
    return
  }
  previewing.value = true
  try {
    const preview = await books.previewImport({
      format: importFormat.value,
      bookId:
        importDestination.value === 'existing_book' ? activeBook.value?.id : undefined,
      text: importText.value,
      file: importFile.value,
    })
    importPreview.value = preview
    if (!importBookTitle.value.trim()) {
      importBookTitle.value = preview.suggested_title
    }
    if (preview.conflict_unit_count > 0 && importDestination.value === 'existing_book') {
      ElMessage.warning(
        `有 ${preview.conflict_unit_count} 个单元已有内容，请确认冲突策略`,
      )
    } else {
      ElMessage.success('预览完成，确认无误后再导入')
    }
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '预览失败')
  } finally {
    previewing.value = false
  }
}

async function doImport() {
  if (importDestination.value === 'existing_book' && !activeBook.value) {
    ElMessage.warning('请先选择教材')
    return
  }
  if (
    importDestination.value === 'existing_book' &&
    importTarget.value === 'current_unit' &&
    !activeUnit.value
  ) {
    ElMessage.warning('请先选择单元')
    return
  }
  if (importFormat.value === 'flashcard_xlsx' && !importFile.value) {
    ElMessage.warning('请上传闪卡 Excel 文件')
    return
  }
  if (!importFile.value && !importText.value.trim()) {
    ElMessage.warning('请上传文件或粘贴文本')
    return
  }
  if (!importPreview.value) {
    await doPreview()
    if (!importPreview.value) return
  }
  if (
    importDestination.value === 'existing_book' &&
    importPreview.value.conflict_unit_count > 0 &&
    importStrategy.value === 'append'
  ) {
    try {
      await ElMessageBox.confirm(
        `当前教材有 ${importPreview.value.conflict_unit_count} 个单元已有内容，追加可能导致重复。仍要追加吗？`,
        '确认追加',
        { type: 'warning' },
      )
    } catch {
      return
    }
  }

  importing.value = true
  try {
    const result = await books.commitImport({
      format: importFormat.value,
      destination: importDestination.value,
      strategy: importStrategy.value,
      target: importTarget.value,
      bookId: activeBook.value?.id,
      bookTitle: importBookTitle.value,
      series: importSeries.value,
      unitId: activeUnit.value?.id,
      fillExamples: importFillExamples.value,
      text: importText.value,
      file: importFile.value,
    })
    if (!result.entries_created && !result.entries_removed) {
      ElMessage.warning('没有写入任何词条（可能都被跳过了）')
      return
    }
    activeBookId.value = result.book_id
    const book = books.getBook(result.book_id)
    activeUnitId.value = book?.units[0]?.id ?? ''
    await refreshUndoBatch()
    ElMessage.success(
      `已导入到「${result.book_title}」：新增 ${result.entries_created} 条` +
        (result.entries_removed ? `，覆盖清除 ${result.entries_removed} 条` : '') +
        (result.entries_skipped ? `，跳过 ${result.entries_skipped} 条` : '') +
        (result.examples_filled ? `，补例句 ${result.examples_filled} 条` : '') +
        (result.batch_id ? '。30 分钟内可撤销' : ''),
    )
    importVisible.value = false
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '导入失败')
  } finally {
    importing.value = false
  }
}

async function onUndoImport() {
  const batch = latestUndoBatch.value
  if (!batch) return
  try {
    await ElMessageBox.confirm(
      `撤销导入「${batch.filename || batch.book_title}」？将删除本次新增词条并尽量恢复被覆盖内容。`,
      '撤销导入',
      { type: 'warning' },
    )
  } catch {
    return
  }
  undoing.value = true
  try {
    await books.undoImport(batch.id)
    await refreshUndoBatch()
    if (activeBookId.value && !books.getBook(activeBookId.value)) {
      activeBookId.value = books.books[0]?.id ?? ''
      activeUnitId.value = books.books[0]?.units[0]?.id ?? ''
    }
    ElMessage.success('已撤销本次导入')
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '撤销失败')
  } finally {
    undoing.value = false
  }
}
</script>

<style scoped>
.books {
  display: grid;
  grid-template-columns: 280px minmax(0, 1fr);
  gap: 0;
  min-height: calc(100vh - 120px);
  background: #fff;
  border: 1px solid #ebeef5;
  border-radius: 12px;
  overflow: hidden;
}
.nav-pane {
  border-right: 1px solid #ebeef5;
  background: #fafbfc;
  display: flex;
  flex-direction: column;
  min-height: 100%;
}
.nav-head {
  display: flex;
  align-items: center;
  justify-content: space-between;
  padding: 14px 14px 10px;
}
.nav-title {
  font-size: 14px;
  font-weight: 700;
  color: #303133;
}
.book-tree {
  flex: 1;
  padding: 0 8px 12px;
  background: transparent;
}
.book-tree :deep(.el-tree-node__content) {
  height: auto;
  min-height: 36px;
  border-radius: 8px;
  padding: 4px 6px;
  cursor: grab;
}
.book-tree :deep(.el-tree-node.is-current > .el-tree-node__content) {
  background: #ecf5ff;
}
.book-tree :deep(.el-tree-node.is-dropping > .el-tree-node__content) {
  background: #ecf5ff;
}
.tree-node {
  display: flex;
  align-items: center;
  gap: 6px;
  width: 100%;
  padding-right: 2px;
  line-height: 1.35;
}
.tree-node.book .tree-label {
  flex: 1;
  min-width: 0;
  font-weight: 600;
  color: #303133;
  white-space: normal;
}
.tree-node.unit .tree-label {
  flex: 1;
  min-width: 0;
  color: #606266;
}
.tree-meta {
  flex-shrink: 0;
  font-size: 12px;
  color: #909399;
}
.workspace {
  padding: 16px 18px 18px;
  min-width: 0;
  background: #fff;
}
.workspace--empty {
  display: grid;
  place-items: center;
}
.workspace-head {
  display: flex;
  align-items: flex-start;
  justify-content: space-between;
  gap: 12px;
  margin-bottom: 14px;
  padding-bottom: 12px;
  border-bottom: 1px solid #f0f2f5;
}
.crumb-main {
  display: flex;
  align-items: center;
  gap: 8px;
  flex-wrap: wrap;
}
.crumb-sub {
  margin-top: 6px;
  font-size: 13px;
  color: #909399;
}
.dot {
  margin: 0 4px;
}
.actions {
  display: flex;
  align-items: center;
  gap: 6px;
  flex-wrap: wrap;
}
.entry-toolbar {
  display: flex;
  gap: 8px;
  align-items: center;
  margin-bottom: 12px;
  flex-wrap: wrap;
}
.entry-search {
  width: 220px;
  margin-left: auto;
}
.pager {
  display: flex;
  justify-content: flex-end;
  margin-top: 12px;
}
.import-preview {
  margin-top: 14px;
  border: 1px solid #ebeef5;
  border-radius: 8px;
  padding: 10px 12px;
  background: #fafafa;
}
.import-preview__title {
  font-weight: 600;
  margin-bottom: 8px;
}
.import-preview__title .warn,
.import-preview .warn {
  color: #e6a23c;
  font-weight: 500;
}
.entry-thumb {
  width: 40px;
  height: 40px;
  object-fit: cover;
  border-radius: 8px;
  display: block;
  background: #f2f3f5;
}
</style>
