import { apiFetch } from './client'

export interface ApiFeedback {
  id: number
  user_id: number
  username: string
  nickname: string
  content: string
  created_at: string
}

export interface FeedbackRow {
  id: number
  userId: number
  username: string
  nickname: string
  content: string
  createdAt: string
}

function mapFeedback(r: ApiFeedback): FeedbackRow {
  return {
    id: r.id,
    userId: r.user_id,
    username: r.username,
    nickname: r.nickname,
    content: r.content,
    createdAt: r.created_at,
  }
}

export function listFeedback(token: string) {
  return apiFetch<ApiFeedback[]>('/admin/feedback', { token }).then((rows) =>
    rows.map(mapFeedback),
  )
}