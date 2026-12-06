import { apiFetch } from './client'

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