import { defineStore } from 'pinia'
import { computed, ref } from 'vue'
import {
  createBook,
  createEntry,
  createUnit,
  deleteBook,
  deleteEntry,
  deleteUnit,
  commitBookImport,
  fillUnitExamples,
  listBooks,
  listRecentImportBatches,
  previewBookImport,
  undoImportBatch,
  updateBook as patchBook,
  updateEntryApi,
  updateUnit,
  type BookImportDestination,
  type BookImportFormat,
  type BookImportStrategy,
  type BookImportTarget,
} from '../api/books'
import { useAuthStore } from './auth'
import type { Textbook, WordEntry, WordKind } from '../types'

export const useBooksStore = defineStore('books', () => {
  const books = ref<Textbook[]>([])
  const loading = ref(false)
  const loaded = ref(false)

  const bookCount = computed(() => books.value.length)
  const entryCount = computed(() =>
    books.value.reduce(
      (sum, b) => sum + b.units.reduce((s, u) => s + u.entries.length, 0),
      0,
    ),
  )
  const unitCount = computed(() =>
    books.value.reduce((sum, b) => sum + b.units.length, 0),
  )

  function token() {
    const auth = useAuthStore()
    if (!auth.state.token) throw new Error('未登录')
    return auth.state.token
  }

  function replaceBook(next: Textbook) {
    const idx = books.value.findIndex((b) => b.id === next.id)
    if (idx >= 0) books.value[idx] = next
    else books.value = [next, ...books.value]
  }

  function sortBooksInPlace() {
    books.value.sort(
      (a, b) => a.sortOrder - b.sortOrder || a.id - b.id,
    )
    for (const book of books.value) {
      book.units.sort((a, b) => a.sortOrder - b.sortOrder || a.id - b.id)
    }
  }

  async function fetchAll() {
    loading.value = true
    try {
      books.value = await listBooks(token())
      sortBooksInPlace()
      loaded.value = true
    } finally {
      loading.value = false
    }
  }

  function getBook(id: number) {
    return books.value.find((b) => b.id === id)
  }

  async function reloadBook(bookId: number) {
    const rows = await listBooks(token())
    const found = rows.find((b) => b.id === bookId)
    if (found) replaceBook(found)
    else books.value = rows
    return found
  }

  async function addBook(input: { title: string; series: string; subtitle?: string }) {
    const title = input.title.trim()
    if (!title) throw new Error('请输入书名')
    const minSort = books.value.reduce(
      (m, b) => Math.min(m, b.sortOrder),
      0,
    )
    let book = await createBook(token(), {
      title,
      series: input.series.trim() || '机构自编',
      subtitle: input.subtitle?.trim(),
      sort_order: minSort - 10,
    })
    if (!book.units.length) {
      const unit = await createUnit(token(), book.id, { title: 'Unit 1' })
      book = { ...book, units: [unit] }
    }
    replaceBook(book)
    sortBooksInPlace()
    return book
  }

  async function updateBook(
    id: number,
    patch: Partial<Pick<Textbook, 'title' | 'series' | 'subtitle' | 'sortOrder'>>,
  ) {
    const body: {
      title?: string
      series?: string
      subtitle?: string
      sort_order?: number
    } = {}
    if (patch.title !== undefined) body.title = patch.title.trim() || undefined
    if (patch.series !== undefined) body.series = patch.series.trim()
    if (patch.subtitle !== undefined) body.subtitle = patch.subtitle.trim()
    if (patch.sortOrder !== undefined) body.sort_order = patch.sortOrder
    const updated = await patchBook(token(), id, body)
    replaceBook({ ...updated, units: getBook(id)?.units ?? updated.units })
    sortBooksInPlace()
  }

  async function reorderBooks(orderedIds: number[]) {
    await Promise.all(
      orderedIds.map((id, idx) => patchBook(token(), id, { sort_order: idx * 10 })),
    )
    await fetchAll()
  }

  async function reorderUnits(bookId: number, orderedIds: number[]) {
    await Promise.all(
      orderedIds.map((id, idx) =>
        updateUnit(token(), bookId, id, { sort_order: idx * 10 }),
      ),
    )
    await reloadBook(bookId)
    sortBooksInPlace()
  }

  async function moveBook(bookId: number, direction: -1 | 1) {
    const list = books.value.map((b) => b.id)
    const i = list.indexOf(bookId)
    const j = i + direction
    if (i < 0 || j < 0 || j >= list.length) return
    ;[list[i], list[j]] = [list[j], list[i]]
    await reorderBooks(list)
  }

  async function moveUnit(bookId: number, unitId: number, direction: -1 | 1) {
    const book = getBook(bookId)
    if (!book) return
    const list = book.units.map((u) => u.id)
    const i = list.indexOf(unitId)
    const j = i + direction
    if (i < 0 || j < 0 || j >= list.length) return
    ;[list[i], list[j]] = [list[j], list[i]]
    await reorderUnits(bookId, list)
  }

  async function removeBook(id: number) {
    await deleteBook(token(), id)
    books.value = books.value.filter((b) => b.id !== id)
  }

  async function addUnit(bookId: number, title: string) {
    const book = getBook(bookId)
    if (!book) throw new Error('教材不存在')
    const unit = await createUnit(token(), bookId, {
      title: title.trim() || `Unit ${book.units.length + 1}`,
    })
    book.units.push(unit)
    await reloadBook(bookId)
    return unit
  }

  async function renameUnit(bookId: number, unitId: number, title: string) {
    await updateUnit(token(), bookId, unitId, { title: title.trim() })
    const book = getBook(bookId)
    const unit = book?.units.find((u) => u.id === unitId)
    if (unit) unit.title = title.trim() || unit.title
  }

  async function removeUnit(bookId: number, unitId: number) {
    const book = getBook(bookId)
    if (!book) throw new Error('教材不存在')
    if (book.units.length <= 1) throw new Error('至少保留一个单元')
    await deleteUnit(token(), bookId, unitId)
    book.units = book.units.filter((u) => u.id !== unitId)
  }

  async function addEntry(
    bookId: number,
    unitId: number,
    input: Omit<WordEntry, 'id'>,
  ) {
    if (!input.en.trim() || !input.zh.trim()) throw new Error('请填写英文和释义')
    const entry = await createEntry(token(), bookId, unitId, {
      ...input,
      en: input.en.trim(),
      zh: input.zh.trim(),
      kind: input.kind || 'word',
    })
    const book = getBook(bookId)
    const unit = book?.units.find((u) => u.id === unitId)
    if (unit) unit.entries.unshift(entry)
    return entry
  }

  async function updateEntry(
    bookId: number,
    unitId: number,
    entryId: number,
    patch: Partial<Omit<WordEntry, 'id'>>,
  ) {
    const entry = await updateEntryApi(token(), bookId, unitId, entryId, patch)
    const unit = getBook(bookId)?.units.find((u) => u.id === unitId)
    const idx = unit?.entries.findIndex((e) => e.id === entryId) ?? -1
    if (unit && idx >= 0) unit.entries[idx] = entry
  }

  async function removeEntry(bookId: number, unitId: number, entryId: number) {
    await deleteEntry(token(), bookId, unitId, entryId)
    const unit = getBook(bookId)?.units.find((u) => u.id === unitId)
    if (unit) unit.entries = unit.entries.filter((e) => e.id !== entryId)
  }

  async function importEntries(
    bookId: number,
    unitId: number,
    rows: Array<Partial<WordEntry> & { en?: string; zh?: string }>,
  ) {
    let count = 0
    for (const row of rows) {
      if (!row.en?.trim() || !row.zh?.trim()) continue
      const kind = (['word', 'phrase', 'sentence'].includes(row.kind || '')
        ? row.kind
        : 'word') as WordKind
      await addEntry(bookId, unitId, {
        en: row.en,
        zh: row.zh,
        ipaUk: row.ipaUk,
        ipaUs: row.ipaUs,
        exampleEn: row.exampleEn,
        exampleZh: row.exampleZh,
        kind,
      })
      count += 1
    }
    return count
  }

  async function previewImport(input: {
    format: BookImportFormat
    bookId?: number
    text?: string
    file?: File | null
  }) {
    return previewBookImport(token(), input)
  }

  async function commitImport(input: {
    format: BookImportFormat
    destination: BookImportDestination
    strategy: BookImportStrategy
    target: BookImportTarget
    bookId?: number
    bookTitle?: string
    series?: string
    unitId?: number
    fillExamples?: boolean
    text?: string
    file?: File | null
  }) {
    const result = await commitBookImport(token(), input)
    await fetchAll()
    return result
  }

  async function fillExamples(
    bookId: number,
    unitId: number,
    opts: { entryIds?: number[]; overwrite?: boolean } = {},
  ) {
    const result = await fillUnitExamples(token(), bookId, unitId, {
      entry_ids: opts.entryIds,
      overwrite: opts.overwrite,
    })
    await reloadBook(bookId)
    return result
  }

  async function recentImportBatches(limit = 8) {
    return listRecentImportBatches(token(), limit)
  }

  async function undoImport(batchId: number) {
    const batch = await undoImportBatch(token(), batchId)
    await fetchAll()
    return batch
  }

  return {
    books,
    loading,
    loaded,
    bookCount,
    unitCount,
    entryCount,
    fetchAll,
    getBook,
    addBook,
    updateBook,
    reorderBooks,
    reorderUnits,
    moveBook,
    moveUnit,
    removeBook,
    addUnit,
    renameUnit,
    removeUnit,
    addEntry,
    updateEntry,
    removeEntry,
    importEntries,
    previewImport,
    commitImport,
    fillExamples,
    recentImportBatches,
    undoImport,
  }
})