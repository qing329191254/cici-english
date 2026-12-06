import { apiFetch } from './client'

export interface PracticeEntry {
  enabled: boolean
  title: string
  subtitle: string
  system_prompt: string
}

export interface PracticeSettings {
  global_system_prompt: string
  free_talk: PracticeEntry
  word_set_talk: PracticeEntry
}

export interface PracticeCategory {
  id: number
  name: string
  sort_order: number
  is_active: boolean
}

export interface PracticeTopic {
  id: number
  slug: string
  category_id: number
  category_name: string
  title: string
  focus_en: string
  subtitle: string
  system_prompt: string
  sort_order: number
  is_active: boolean
}

export interface PracticeScene {
  id: number
  slug: string
  title: string
  focus_en: string
  ai_role: string
  learner_role: string
  ai_role_en: string
  learner_role_en: string
  system_prompt: string
  sort_order: number
  is_active: boolean
}

export function fetchPracticeSettings(token: string) {
  return apiFetch<PracticeSettings>('/admin/practice/settings', { token })
}

export function updatePracticeSettings(
  token: string,
  body: Record<string, unknown>,
) {
  return apiFetch<PracticeSettings>('/admin/practice/settings', {
    token,
    method: 'PUT',
    body: JSON.stringify(body),
  })
}

export function fetchCategories(token: string) {
  return apiFetch<PracticeCategory[]>('/admin/practice/categories', { token })
}

export function createCategory(
  token: string,
  body: Partial<PracticeCategory> & { name: string },
) {
  return apiFetch<PracticeCategory>('/admin/practice/categories', {
    token,
    method: 'POST',
    body: JSON.stringify(body),
  })
}

export function updateCategory(
  token: string,
  id: number,
  body: Partial<PracticeCategory>,
) {
  return apiFetch<PracticeCategory>(`/admin/practice/categories/${id}`, {
    token,
    method: 'PATCH',
    body: JSON.stringify(body),
  })
}

export function deleteCategory(token: string, id: number) {
  return apiFetch<void>(`/admin/practice/categories/${id}`, {
    token,
    method: 'DELETE',
  })
}

export function fetchTopics(token: string) {
  return apiFetch<PracticeTopic[]>('/admin/practice/topics', { token })
}

export function createTopic(token: string, body: Record<string, unknown>) {
  return apiFetch<PracticeTopic>('/admin/practice/topics', {
    token,
    method: 'POST',
    body: JSON.stringify(body),
  })
}

export function updateTopic(
  token: string,
  id: number,
  body: Record<string, unknown>,
) {
  return apiFetch<PracticeTopic>(`/admin/practice/topics/${id}`, {
    token,
    method: 'PATCH',
    body: JSON.stringify(body),
  })
}

export function deleteTopic(token: string, id: number) {
  return apiFetch<void>(`/admin/practice/topics/${id}`, {
    token,
    method: 'DELETE',
  })
}

export function fetchScenes(token: string) {
  return apiFetch<PracticeScene[]>('/admin/practice/scenes', { token })
}

export function createScene(token: string, body: Record<string, unknown>) {
  return apiFetch<PracticeScene>('/admin/practice/scenes', {
    token,
    method: 'POST',
    body: JSON.stringify(body),
  })
}

export function updateScene(
  token: string,
  id: number,
  body: Record<string, unknown>,
) {
  return apiFetch<PracticeScene>(`/admin/practice/scenes/${id}`, {
    token,
    method: 'PATCH',
    body: JSON.stringify(body),
  })
}

export function deleteScene(token: string, id: number) {
  return apiFetch<void>(`/admin/practice/scenes/${id}`, {
    token,
    method: 'DELETE',
  })
}
