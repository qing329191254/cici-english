import { apiFetch } from './client'

export type LegalDoc = {
  slug: string
  title: string
  updatedAt: string
  body: string
  publicPath: string
}

type ApiLegalDoc = {
  slug: string
  title: string
  updated_at: string
  body: string
  public_path: string
}

function mapDoc(row: ApiLegalDoc): LegalDoc {
  return {
    slug: row.slug,
    title: row.title,
    updatedAt: row.updated_at,
    body: row.body,
    publicPath: row.public_path,
  }
}

export function listLegalDocs(token: string) {
  return apiFetch<ApiLegalDoc[]>('/admin/legal', { token }).then((rows) =>
    rows.map(mapDoc),
  )
}

export function getLegalDoc(token: string, slug: string) {
  return apiFetch<ApiLegalDoc>(`/admin/legal/${slug}`, { token }).then(mapDoc)
}

export function saveLegalDoc(
  token: string,
  slug: string,
  input: { title: string; updatedAt: string; body: string },
) {
  return apiFetch<ApiLegalDoc>(`/admin/legal/${slug}`, {
    method: 'PUT',
    token,
    body: JSON.stringify({
      title: input.title,
      updated_at: input.updatedAt,
      body: input.body,
    }),
  }).then(mapDoc)
}
