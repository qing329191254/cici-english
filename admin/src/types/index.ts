export type UserRole = 'student' | 'teacher'
export type UserStatus = 'active' | 'disabled'
export type WordKind = 'word' | 'phrase' | 'sentence'
export type GiftKind = 'virtual' | 'offline'
export type OrderStatus = 'pending' | 'verified'

export interface AdminUser {
  id: number
  username: string
  nickname: string
  role: UserRole
  className?: string
  status: UserStatus
  points?: number
  createdAt?: string
}

export interface WordEntry {
  id: number
  en: string
  zh: string
  ipaUk?: string
  ipaUs?: string
  exampleEn?: string
  exampleZh?: string
  imageUrl?: string
  kind: WordKind
}

export interface BookUnit {
  id: number
  title: string
  sortOrder: number
  entries: WordEntry[]
}

export interface Textbook {
  id: number
  title: string
  series: string
  subtitle?: string
  sortOrder: number
  units: BookUnit[]
  updatedAt: string
}

export interface MallGift {
  id: number
  slug: string
  title: string
  cost: number
  kind: GiftKind
  description: string
  stock: number
  enabled: boolean
  sortOrder?: number
  iconUrl?: string | null
}

export interface MallOrder {
  id: number
  giftId: number
  giftTitle: string
  cost: number
  kind: GiftKind
  status: OrderStatus
  code: string
  username?: string
  nickname?: string
  userDeleted?: boolean
  createdAt: string
  verifiedAt?: string
}
