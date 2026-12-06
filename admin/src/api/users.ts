import { apiFetch } from './client'
import type { UserRole } from '../types'

export interface ApiUser {
  id: number
  username: string
  role: UserRole | 'admin'
  nickname: string
  points: number
  is_active: boolean
  class_name?: string | null
  created_at?: string | null
}

export function listUsers(
  token: string,
  params?: { role?: string; active?: boolean; keyword?: string },
) {
  const q = new URLSearchParams()
  if (params?.role) q.set('role', params.role)
  if (params?.active !== undefined) q.set('active', String(params.active))
  if (params?.keyword) q.set('keyword', params.keyword)
  const qs = q.toString()
  return apiFetch<ApiUser[]>(`/admin/users${qs ? `?${qs}` : ''}`, { token })
}

export function createUser(
  token: string,
  body: {
    username: string
    password: string
    role: UserRole
    nickname?: string
    class_name?: string
  },
) {
  return apiFetch<ApiUser>('/admin/users', {
    method: 'POST',
    token,
    body: JSON.stringify(body),
  })
}

export function updateUser(
  token: string,
  id: number,
  body: {
    nickname?: string
    role?: UserRole
    class_name?: string
    is_active?: boolean
    password?: string
  },
) {
  return apiFetch<ApiUser>(`/admin/users/${id}`, {
    method: 'PATCH',
    token,
    body: JSON.stringify(body),
  })
}

export function resetUserPassword(token: string, id: number, password = '123456') {
  return apiFetch<ApiUser>(
    `/admin/users/${id}/reset-password?password=${encodeURIComponent(password)}`,
    { method: 'POST', token },
  )
}

export function deleteUser(token: string, id: number) {
  return apiFetch<void>(`/admin/users/${id}`, { method: 'DELETE', token })
}
