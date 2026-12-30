import { apiFetch } from './client'

export interface HomeworkSettings {
  speak_pass_score: number
}

export function fetchHomeworkSettings(token: string) {
  return apiFetch<HomeworkSettings>('/admin/homework/settings', { token })
}

export function updateHomeworkSettings(token: string, body: HomeworkSettings) {
  return apiFetch<HomeworkSettings>('/admin/homework/settings', {
    method: 'PUT',
    token,
    body: JSON.stringify(body),
  })
}
