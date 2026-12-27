import { apiFetch, apiUpload } from './client'
import type { GiftKind, MallGift, MallOrder, OrderStatus } from '../types'

export interface ApiMallGift {
  id: number
  slug: string
  title: string
  cost: number
  kind: GiftKind
  description: string
  stock: number
  enabled: boolean
  sort_order: number
  icon_url?: string | null
}

export interface ApiMallOrder {
  id: number
  gift_id: number
  gift_slug: string
  gift_title: string
  cost: number
  kind: GiftKind
  status: OrderStatus
  verify_code: string
  created_at: string
  verified_at: string | null
  user_id?: number | null
  username?: string
  nickname?: string
  user_deleted?: boolean
}

export function mapGift(g: ApiMallGift): MallGift {
  return {
    id: g.id,
    slug: g.slug,
    title: g.title,
    cost: g.cost,
    kind: g.kind,
    description: g.description,
    stock: g.stock,
    enabled: g.enabled,
    sortOrder: g.sort_order,
    iconUrl: g.icon_url ?? null,
  }
}

export function mapOrder(o: ApiMallOrder): MallOrder {
  return {
    id: o.id,
    giftId: o.gift_id,
    giftTitle: o.gift_title,
    cost: o.cost,
    kind: o.kind,
    status: o.status,
    code: o.verify_code,
    username: o.username || '',
    nickname: o.nickname || '',
    userDeleted: Boolean(o.user_deleted),
    createdAt: o.created_at,
    verifiedAt: o.verified_at || undefined,
  }
}

export function listGifts(token: string) {
  return apiFetch<ApiMallGift[]>('/admin/mall/gifts', { token }).then((rows) =>
    rows.map(mapGift),
  )
}

export function createGift(
  token: string,
  body: {
    slug?: string
    title: string
    cost: number
    kind: GiftKind
    description?: string
    stock?: number
    enabled?: boolean
    sort_order?: number
  },
) {
  return apiFetch<ApiMallGift>('/admin/mall/gifts', {
    method: 'POST',
    token,
    body: JSON.stringify(body),
  }).then(mapGift)
}

export function updateGiftApi(
  token: string,
  id: number,
  body: Partial<{
    title: string
    cost: number
    kind: GiftKind
    description: string
    stock: number
    enabled: boolean
    sort_order: number
    clear_icon: boolean
  }>,
) {
  return apiFetch<ApiMallGift>(`/admin/mall/gifts/${id}`, {
    method: 'PATCH',
    token,
    body: JSON.stringify(body),
  }).then(mapGift)
}

export function uploadGiftIcon(token: string, id: number, file: File) {
  const form = new FormData()
  form.append('file', file)
  return apiUpload<ApiMallGift>(`/admin/mall/gifts/${id}/icon`, form, { token }).then(
    mapGift,
  )
}

export function deleteGift(token: string, id: number) {
  return apiFetch<void>(`/admin/mall/gifts/${id}`, { method: 'DELETE', token })
}

export function listOrders(token: string) {
  return apiFetch<ApiMallOrder[]>('/admin/mall/orders', { token }).then((rows) =>
    rows.map(mapOrder),
  )
}

export function verifyOrder(token: string, id: number) {
  return apiFetch<ApiMallOrder>(`/admin/mall/orders/${id}/verify`, {
    method: 'POST',
    token,
  }).then(mapOrder)
}
