import { apiFetch, apiUpload } from './client'

export interface GameCatalogItem {
  id: number
  key: string
  title: string
  cover_url: string | null
  is_published: boolean
  sort_order: number
}

export function fetchGames(token: string) {
  return apiFetch<GameCatalogItem[]>('/admin/games', { token })
}

export function updateGame(
  token: string,
  id: number,
  body: Partial<{
    title: string
    is_published: boolean
    sort_order: number
    clear_cover: boolean
  }>,
) {
  return apiFetch<GameCatalogItem>(`/admin/games/${id}`, {
    token,
    method: 'PATCH',
    body: JSON.stringify(body),
  })
}

export function uploadGameCover(token: string, id: number, file: File) {
  const form = new FormData()
  form.append('file', file)
  return apiUpload<GameCatalogItem>(`/admin/games/${id}/cover`, form, { token })
}
