import { apiFetch } from './client'

export interface LoginResult {
  access_token: string
  token_type: string
  role: string
  user_id: number
  nickname: string
  points: number
}

export function login(username: string, password: string) {
  return apiFetch<LoginResult>('/auth/login', {
    method: 'POST',
    body: JSON.stringify({ username, password }),
  })
}

export interface MeResult {
  id: number
  username: string
  role: string
  nickname: string
  points: number
  is_active: boolean
}

export function fetchMe(token: string) {
  return apiFetch<MeResult>('/auth/me', { token })
}
