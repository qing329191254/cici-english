import type { WordEntry, WordKind } from '../types'

/** Parse simple CSV (supports quoted fields). */
export function parseCsv(text: string): string[][] {
  const rows: string[][] = []
  let row: string[] = []
  let cell = ''
  let inQuotes = false

  const pushCell = () => {
    row.push(cell)
    cell = ''
  }
  const pushRow = () => {
    if (row.some((c) => c.trim())) rows.push(row)
    row = []
  }

  for (let i = 0; i < text.length; i++) {
    const ch = text[i]
    const next = text[i + 1]
    if (inQuotes) {
      if (ch === '"' && next === '"') {
        cell += '"'
        i += 1
      } else if (ch === '"') {
        inQuotes = false
      } else {
        cell += ch
      }
      continue
    }
    if (ch === '"') {
      inQuotes = true
      continue
    }
    if (ch === ',') {
      pushCell()
      continue
    }
    if (ch === '\n') {
      pushCell()
      pushRow()
      continue
    }
    if (ch === '\r') continue
    cell += ch
  }
  pushCell()
  pushRow()
  return rows
}

const HEADER_MAP: Record<string, keyof WordEntry | 'kind'> = {
  en: 'en',
  english: 'en',
  word: 'en',
  zh: 'zh',
  chinese: 'zh',
  meaning: 'zh',
  ipauk: 'ipaUk',
  ipa_uk: 'ipaUk',
  ipaus: 'ipaUs',
  ipa_us: 'ipaUs',
  exampleen: 'exampleEn',
  example_en: 'exampleEn',
  examplezh: 'exampleZh',
  example_zh: 'exampleZh',
  kind: 'kind',
  type: 'kind',
}

export function parseWordCsv(text: string): Array<Partial<WordEntry> & { en?: string; zh?: string }> {
  const rows = parseCsv(text.trim())
  if (!rows.length) return []

  const header = rows[0].map((h) => h.trim().toLowerCase().replace(/\s+/g, '_'))
  const mapped = header.map((h) => HEADER_MAP[h])
  const hasHeader = mapped.some(Boolean)

  const dataRows = hasHeader ? rows.slice(1) : rows
  const keys = hasHeader
    ? mapped
    : (['en', 'zh', 'ipaUk', 'ipaUs', 'exampleEn', 'exampleZh', 'kind'] as const)

  return dataRows.map((cols) => {
    const item: Partial<WordEntry> & { en?: string; zh?: string } = {}
    cols.forEach((val, i) => {
      const key = (hasHeader ? keys[i] : keys[i]) as keyof WordEntry | undefined
      if (!key) return
      const v = val.trim()
      if (!v) return
      if (key === 'kind') {
        const kind = v.toLowerCase() as WordKind
        item.kind = ['word', 'phrase', 'sentence'].includes(kind) ? kind : 'word'
      } else {
        ;(item as Record<string, string>)[key] = v
      }
    })
    return item
  })
}
