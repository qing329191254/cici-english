import { apiFetch } from './client'

export interface PointsLedgerItem {
  id: number
  user_id: number
  delta: number
  title: string
  created_at: string
  actor_user_id?: number | null
  actor_username?: string
  actor_nickname?: string
}

export interface PointsLedgerPage {
  items: PointsLedgerItem[]
  has_more: boolean
  offset: number
  limit: number
  points: number
}

export interface PointsSettings {
  homework_submit_points: number
}

export function fetchPointsSettings(token: string) {
  return apiFetch<PointsSettings>('/admin/points/settings', { token })
}

export function updatePointsSettings(token: string, body: PointsSettings) {
  return apiFetch<PointsSettings>('/admin/points/settings', {
    method: 'PUT',
    token,
    body: JSON.stringify(body),
  })
}

export function adjustPoints(
  token: string,
  body: { user_id?: number; username?: string; delta: number; title: string },
) {
  return apiFetch<{ ok: boolean; points: number }>('/admin/points/adjust', {
    method: 'POST',
    token,
    body: JSON.stringify(body),
  })
}

export function fetchUserLedger(
  token: string,
  params: { user_id: number; limit?: number; offset?: number; q?: string },
) {
  const q = new URLSearchParams()
  q.set('user_id', String(params.user_id))
  if (params.limit != null) q.set('limit', String(params.limit))
  if (params.offset != null) q.set('offset', String(params.offset))
  if (params.q?.trim()) q.set('q', params.q.trim())
  return apiFetch<PointsLedgerPage>(`/admin/points/ledger?${q.toString()}`, { token })
}
