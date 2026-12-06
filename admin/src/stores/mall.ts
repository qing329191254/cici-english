import { defineStore } from 'pinia'
import { computed, ref } from 'vue'
import {
  createGift,
  deleteGift,
  listGifts,
  listOrders,
  updateGiftApi,
  uploadGiftIcon,
  verifyOrder as verifyOrderApi,
} from '../api/mall'
import { useAuthStore } from './auth'
import type { GiftKind, MallGift, MallOrder, OrderStatus } from '../types'

export const useMallStore = defineStore('mall', () => {
  const gifts = ref<MallGift[]>([])
  const orders = ref<MallOrder[]>([])
  const loading = ref(false)
  const loaded = ref(false)

  const giftCount = computed(() => gifts.value.length)
  const pendingCount = computed(
    () => orders.value.filter((o) => o.status === 'pending').length,
  )

  function token() {
    const auth = useAuthStore()
    if (!auth.state.token) throw new Error('未登录')
    return auth.state.token
  }

  function replaceGift(gift: MallGift) {
    const idx = gifts.value.findIndex((g) => g.id === gift.id)
    if (idx >= 0) gifts.value[idx] = gift
    else gifts.value = [gift, ...gifts.value]
  }

  async function fetchAll() {
    loading.value = true
    try {
      const [g, o] = await Promise.all([listGifts(token()), listOrders(token())])
      gifts.value = g
      orders.value = o
      loaded.value = true
    } finally {
      loading.value = false
    }
  }

  function listGiftsLocal(filters?: { kind?: GiftKind | ''; keyword?: string }) {
    const kind = filters?.kind || ''
    const keyword = (filters?.keyword || '').trim().toLowerCase()
    return gifts.value.filter((g) => {
      if (kind && g.kind !== kind) return false
      if (!keyword) return true
      return (
        g.title.toLowerCase().includes(keyword) ||
        g.description.toLowerCase().includes(keyword)
      )
    })
  }

  function listOrdersLocal(filters?: { status?: OrderStatus | ''; keyword?: string }) {
    const status = filters?.status || ''
    const keyword = (filters?.keyword || '').trim().toLowerCase()
    return orders.value.filter((o) => {
      if (status && o.status !== status) return false
      if (!keyword) return true
      return (
        o.code.toLowerCase().includes(keyword) ||
        o.giftTitle.toLowerCase().includes(keyword) ||
        (o.username || '').toLowerCase().includes(keyword) ||
        (o.nickname || '').toLowerCase().includes(keyword)
      )
    })
  }

  async function addGift(
    input: Omit<MallGift, 'id' | 'enabled' | 'slug' | 'sortOrder' | 'iconUrl'> & {
      enabled?: boolean
    },
  ) {
    if (!input.title.trim()) throw new Error('请输入礼品名称')
    if (input.cost <= 0) throw new Error('积分须大于 0')
    const gift = await createGift(token(), {
      title: input.title.trim(),
      cost: Math.floor(input.cost),
      kind: input.kind,
      description: input.description.trim(),
      stock: Math.max(0, Math.floor(input.stock)),
      enabled: input.enabled ?? true,
    })
    gifts.value = [gift, ...gifts.value.filter((g) => g.id !== gift.id)]
    return gift
  }

  async function updateGift(
    id: number,
    patch: Partial<Omit<MallGift, 'id' | 'slug' | 'iconUrl'>> & { clearIcon?: boolean },
  ) {
    const prev = gifts.value.find((g) => g.id === id)
    if (!prev) throw new Error('礼品不存在')
    const body: Parameters<typeof updateGiftApi>[2] = {}
    if (patch.title !== undefined) body.title = patch.title.trim()
    if (patch.cost !== undefined) body.cost = Math.floor(patch.cost)
    if (patch.kind !== undefined) body.kind = patch.kind
    if (patch.description !== undefined) body.description = patch.description.trim()
    if (patch.stock !== undefined) body.stock = Math.max(0, Math.floor(patch.stock))
    if (patch.enabled !== undefined) body.enabled = patch.enabled
    if (patch.clearIcon) body.clear_icon = true
    const updated = await updateGiftApi(token(), id, body)
    replaceGift(updated)
    return updated
  }

  async function uploadIcon(id: number, file: File) {
    const updated = await uploadGiftIcon(token(), id, file)
    replaceGift(updated)
    return updated
  }

  async function removeGift(id: number) {
    await deleteGift(token(), id)
    gifts.value = gifts.value.filter((g) => g.id !== id)
  }

  async function verifyOrder(id: number) {
    const updated = await verifyOrderApi(token(), id)
    const idx = orders.value.findIndex((o) => o.id === id)
    if (idx >= 0) orders.value[idx] = { ...orders.value[idx], ...updated }
  }

  return {
    gifts,
    orders,
    loading,
    loaded,
    giftCount,
    pendingCount,
    fetchAll,
    listGifts: listGiftsLocal,
    listOrders: listOrdersLocal,
    addGift,
    updateGift,
    uploadIcon,
    removeGift,
    verifyOrder,
  }
})
