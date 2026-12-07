import { defineStore } from 'pinia'
import { computed, ref } from 'vue'
import {
  createUser,
  deleteUser,
  listUsers,
  resetUserPassword,
  updateUser,
  type ApiUser,
} from '../api/users'
import {
  adjustPoints as adjustPointsApi,
  fetchUserLedger,
  type PointsLedgerItem,
} from '../api/points'
import { useAuthStore } from './auth'
import type { AdminUser, UserRole, UserStatus } from '../types'

function mapUser(u: ApiUser): AdminUser | null {
  if (u.role !== 'student' && u.role !== 'teacher') return null
  return {
    id: u.id,
    username: u.username,
    nickname: u.nickname || u.username,
    role: u.role,
    className: u.class_name || undefined,
    status: u.is_active ? 'active' : 'disabled',
    points: u.points,
    createdAt: u.created_at || undefined,
  }
}

export const useUsersStore = defineStore('users', () => {
  const users = ref<AdminUser[]>([])
  const loading = ref(false)
  const loaded = ref(false)

  const total = computed(() => users.value.length)
  const studentCount = computed(() => users.value.filter((u) => u.role === 'student').length)
  const teacherCount = computed(() => users.value.filter((u) => u.role === 'teacher').length)
  const activeCount = computed(() => users.value.filter((u) => u.status === 'active').length)

  function token() {
    const auth = useAuthStore()
    if (!auth.state.token) throw new Error('未登录')
    return auth.state.token
  }

  async function fetchAll() {
    loading.value = true
    try {
      const rows = await listUsers(token())
      users.value = rows.map(mapUser).filter((u): u is AdminUser => u !== null)
      loaded.value = true
    } finally {
      loading.value = false
    }
  }

  function list(filters?: { role?: UserRole | ''; status?: UserStatus | ''; keyword?: string }) {
    const role = filters?.role || ''
    const status = filters?.status || ''
    const keyword = (filters?.keyword || '').trim().toLowerCase()
    return users.value.filter((u) => {
      if (role && u.role !== role) return false
      if (status && u.status !== status) return false
      if (!keyword) return true
      return (
        u.username.toLowerCase().includes(keyword) ||
        u.nickname.toLowerCase().includes(keyword) ||
        (u.className || '').toLowerCase().includes(keyword)
      )
    })
  }

  async function add(input: {
    username: string
    nickname: string
    role: UserRole
    className?: string
    password: string
  }) {
    const username = input.username.trim()
    if (!username) throw new Error('请输入手机号')
    if (!input.password.trim()) throw new Error('请设置初始密码')

    const created = await createUser(token(), {
      username,
      password: input.password.trim(),
      role: input.role,
      nickname: input.nickname.trim() || username,
      class_name: input.role === 'student' ? input.className?.trim() || undefined : undefined,
    })
    const mapped = mapUser(created)
    if (mapped) users.value = [mapped, ...users.value.filter((u) => u.id !== mapped.id)]
    return mapped
  }

  async function update(
    id: number,
    patch: Partial<Pick<AdminUser, 'nickname' | 'role' | 'className' | 'status'>>,
  ) {
    const body: {
      nickname?: string
      role?: UserRole
      class_name?: string
      is_active?: boolean
    } = {}
    if (patch.nickname !== undefined) body.nickname = patch.nickname.trim()
    if (patch.role !== undefined) body.role = patch.role
    if (patch.className !== undefined) body.class_name = patch.className.trim()
    if (patch.status !== undefined) body.is_active = patch.status === 'active'

    const updated = await updateUser(token(), id, body)
    const mapped = mapUser(updated)
    if (!mapped) {
      users.value = users.value.filter((u) => u.id !== id)
      return
    }
    const idx = users.value.findIndex((u) => u.id === id)
    if (idx >= 0) users.value[idx] = mapped
    else users.value = [mapped, ...users.value]
  }

  async function resetPassword(id: number, password = '123456') {
    await resetUserPassword(token(), id, password)
  }

  async function setStatus(id: number, status: UserStatus) {
    await update(id, { status })
  }

  async function remove(id: number) {
    await deleteUser(token(), id)
    users.value = users.value.filter((u) => u.id !== id)
  }

  async function adjustPoints(id: number, delta: number, title: string) {
    const res = await adjustPointsApi(token(), { user_id: id, delta, title })
    const idx = users.value.findIndex((u) => u.id === id)
    if (idx >= 0) users.value[idx] = { ...users.value[idx], points: res.points }
    return res.points
  }

  async function loadLedger(
    id: number,
    opts?: { limit?: number; offset?: number; q?: string },
  ): Promise<{ items: PointsLedgerItem[]; hasMore: boolean; points: number }> {
    const res = await fetchUserLedger(token(), {
      user_id: id,
      limit: opts?.limit ?? 20,
      offset: opts?.offset ?? 0,
      q: opts?.q,
    })
    const idx = users.value.findIndex((u) => u.id === id)
    if (idx >= 0) users.value[idx] = { ...users.value[idx], points: res.points }
    return { items: res.items, hasMore: res.has_more, points: res.points }
  }

  return {
    users,
    loading,
    loaded,
    total,
    studentCount,
    teacherCount,
    activeCount,
    fetchAll,
    list,
    add,
    update,
    resetPassword,
    setStatus,
    remove,
    adjustPoints,
    loadLedger,
  }
})
