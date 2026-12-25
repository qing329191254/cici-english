import { apiFetch, apiUpload } from './client'
import type { BookUnit, Textbook, WordEntry, WordKind } from '../types'

export type BookImportFormat =
  | 'auto'
  | 'csv'
  | 'word_list'
  | 'lesson_dialog'
  | 'recite_list'
  | 'exam_list'
  | 'flashcard_xlsx'
export type BookImportTarget = 'split_units' | 'current_unit'
export type BookImportDestination = 'new_book' | 'existing_book'
export type BookImportStrategy = 'overwrite_units' | 'append' | 'skip_existing'

export interface BookImportSampleItem {
  en: string
  zh: string
}

export interface BookImportUnitPreview {
  title: string
  entry_count: number
  sample_ens: string[]
  sample_items?: BookImportSampleItem[]
  existing_count: number
  incoming_count: number
  will_conflict: boolean
}

export interface BookImportPreview {
  format: string
  suggested_title: string
  filename: string
  entry_count: number
  unit_count: number
  units: BookImportUnitPreview[]
  conflict_unit_count: number
  warning?: string
}

export interface BookImportResult {
  format: string
  book_id: number
  book_title: string
  created_book: boolean
  strategy: string
  destination: string
  units_created: number
  units_matched: number
  entries_created: number
  entries_skipped: number
  entries_removed: number
  examples_filled: number
  unit_titles: string[]
  batch_id: number | null
  undo_until: string | null
}

export interface FillExamplesResult {
  filled: number
  skipped: number
  failed: number
}

export interface BookImportBatch {
  id: number
  book_id: number
  book_title: string
  created_book: boolean
  format: string
  strategy: string
  destination: string
  filename: string
  created_at: string | null
  undo_until: string | null
  undone_at: string | null
  can_undo: boolean
  entries_created: number
}

export interface ApiWordEntry {
  id: number
  en: string
  zh: string
  ipa_uk: string
  ipa_us: string
  example_en: string
  example_zh: string
  image_key?: string | null
  image_url?: string | null
  kind: WordKind
  sort_order: number
}

export interface ApiBookUnit {
  id: number
  title: string
  sort_order: number
  entries: ApiWordEntry[]
}

export interface ApiTextbook {
  id: number
  title: string
  series: string
  subtitle: string
  sort_order: number
  updated_at: string | null
  units: ApiBookUnit[]
}

export function mapEntry(e: ApiWordEntry): WordEntry {
  return {
    id: e.id,
    en: e.en,
    zh: e.zh,
    ipaUk: e.ipa_uk || undefined,
    ipaUs: e.ipa_us || undefined,
    exampleEn: e.example_en || undefined,
    exampleZh: e.example_zh || undefined,
    imageUrl: e.image_url || undefined,
    kind: e.kind,
  }
}

export function mapUnit(u: ApiBookUnit): BookUnit {
  return {
    id: u.id,
    title: u.title,
    sortOrder: u.sort_order ?? 0,
    entries: (u.entries || []).map(mapEntry),
  }
}

export function mapTextbook(b: ApiTextbook): Textbook {
  return {
    id: b.id,
    title: b.title,
    series: b.series || '机构自编',
    subtitle: b.subtitle?.trim() || undefined,
    sortOrder: b.sort_order ?? 0,
    units: (b.units || []).map(mapUnit),
    updatedAt: b.updated_at || '',
  }
}

function entryCreateBody(input: Omit<WordEntry, 'id'>) {
  return {
    en: input.en,
    zh: input.zh,
    ipa_uk: input.ipaUk ?? '',
    ipa_us: input.ipaUs ?? '',
    example_en: input.exampleEn ?? '',
    example_zh: input.exampleZh ?? '',
    kind: input.kind,
  }
}

function entryPatchBody(patch: Partial<Omit<WordEntry, 'id'>>) {
  const body: Record<string, unknown> = {}
  if (patch.en !== undefined) body.en = patch.en
  if (patch.zh !== undefined) body.zh = patch.zh
  if (patch.ipaUk !== undefined) body.ipa_uk = patch.ipaUk
  if (patch.ipaUs !== undefined) body.ipa_us = patch.ipaUs
  if (patch.exampleEn !== undefined) body.example_en = patch.exampleEn
  if (patch.exampleZh !== undefined) body.example_zh = patch.exampleZh
  if (patch.kind !== undefined) body.kind = patch.kind
  return body
}

export function listBooks(token: string) {
  return apiFetch<ApiTextbook[]>('/admin/books', { token }).then((rows) =>
    rows.map(mapTextbook),
  )
}

export function createBook(
  token: string,
  body: { title: string; series?: string; subtitle?: string; sort_order?: number },
) {
  return apiFetch<ApiTextbook>('/admin/books', {
    method: 'POST',
    token,
    body: JSON.stringify({
      title: body.title,
      series: body.series ?? '',
      subtitle: body.subtitle ?? '',
      sort_order: body.sort_order ?? 0,
    }),
  }).then(mapTextbook)
}

export function updateBook(
  token: string,
  id: number,
  body: { title?: string; series?: string; subtitle?: string; sort_order?: number },
) {
  return apiFetch<ApiTextbook>(`/admin/books/${id}`, {
    method: 'PATCH',
    token,
    body: JSON.stringify(body),
  }).then(mapTextbook)
}

export function deleteBook(token: string, id: number) {
  return apiFetch<void>(`/admin/books/${id}`, { method: 'DELETE', token })
}

export function createUnit(
  token: string,
  bookId: number,
  body: { title: string; sort_order?: number },
) {
  return apiFetch<ApiBookUnit>(`/admin/books/${bookId}/units`, {
    method: 'POST',
    token,
    body: JSON.stringify(body),
  }).then(mapUnit)
}

export function updateUnit(
  token: string,
  bookId: number,
  unitId: number,
  body: { title?: string; sort_order?: number },
) {
  return apiFetch<ApiBookUnit>(`/admin/books/${bookId}/units/${unitId}`, {
    method: 'PATCH',
    token,
    body: JSON.stringify(body),
  }).then(mapUnit)
}

export function deleteUnit(token: string, bookId: number, unitId: number) {
  return apiFetch<void>(`/admin/books/${bookId}/units/${unitId}`, {
    method: 'DELETE',
    token,
  })
}

export function createEntry(
  token: string,
  bookId: number,
  unitId: number,
  input: Omit<WordEntry, 'id'>,
) {
  return apiFetch<ApiWordEntry>(`/admin/books/${bookId}/units/${unitId}/entries`, {
    method: 'POST',
    token,
    body: JSON.stringify(entryCreateBody(input)),
  }).then(mapEntry)
}

export function updateEntryApi(
  token: string,
  bookId: number,
  unitId: number,
  entryId: number,
  patch: Partial<Omit<WordEntry, 'id'>>,
) {
  return apiFetch<ApiWordEntry>(
    `/admin/books/${bookId}/units/${unitId}/entries/${entryId}`,
    {
      method: 'PATCH',
      token,
      body: JSON.stringify(entryPatchBody(patch)),
    },
  ).then(mapEntry)
}

export function deleteEntry(token: string, bookId: number, unitId: number, entryId: number) {
  return apiFetch<void>(`/admin/books/${bookId}/units/${unitId}/entries/${entryId}`, {
    method: 'DELETE',
    token,
  })
}

function appendImportPayload(
  form: FormData,
  input: {
    format: BookImportFormat
    text?: string
    file?: File | null
  },
) {
  form.set('format', input.format)
  if (input.text?.trim()) form.set('text', input.text)
  if (input.file) form.set('file', input.file)
}

export function previewBookImport(
  token: string,
  input: {
    format: BookImportFormat
    bookId?: number
    text?: string
    file?: File | null
  },
) {
  const form = new FormData()
  appendImportPayload(form, input)
  if (input.bookId != null) form.set('book_id', String(input.bookId))
  return apiUpload<BookImportPreview>('/admin/books/import/preview', form, { token })
}

export function commitBookImport(
  token: string,
  input: {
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
  },
) {
  const form = new FormData()
  appendImportPayload(form, input)
  form.set('destination', input.destination)
  form.set('strategy', input.strategy)
  form.set('target', input.target)
  form.set('fill_examples', input.fillExamples === false ? 'false' : 'true')
  if (input.bookId != null) form.set('book_id', String(input.bookId))
  if (input.bookTitle?.trim()) form.set('book_title', input.bookTitle.trim())
  if (input.series?.trim()) form.set('series', input.series.trim())
  if (input.unitId != null) form.set('unit_id', String(input.unitId))
  return apiUpload<BookImportResult>('/admin/books/import/commit', form, { token })
}

export function fillUnitExamples(
  token: string,
  bookId: number,
  unitId: number,
  body: { entry_ids?: number[]; overwrite?: boolean } = {},
) {
  return apiFetch<FillExamplesResult>(
    `/admin/books/${bookId}/units/${unitId}/fill-examples`,
    {
      method: 'POST',
      token,
      body: JSON.stringify({
        entry_ids: body.entry_ids,
        overwrite: body.overwrite ?? false,
      }),
    },
  )
}

export function listRecentImportBatches(token: string, limit = 8) {
  return apiFetch<BookImportBatch[]>(`/admin/books/import/batches/recent?limit=${limit}`, {
    token,
  })
}

export function undoImportBatch(token: string, batchId: number) {
  return apiFetch<BookImportBatch>(`/admin/books/import/batches/${batchId}/undo`, {
    method: 'POST',
    token,
    body: '{}',
  })
}

/** @deprecated use commitBookImport */
export function importBookContent(
  token: string,
  bookId: number,
  input: {
    format: BookImportFormat
    target: BookImportTarget
    unitId?: number
    text?: string
    file?: File | null
  },
) {
  return commitBookImport(token, {
    format: input.format,
    destination: 'existing_book',
    strategy: 'append',
    target: input.target,
    bookId,
    unitId: input.unitId,
    text: input.text,
    file: input.file,
  })
}