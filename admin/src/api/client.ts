const DEFAULT_BASE = ''

export function apiBaseUrl(): string {
  const raw = (import.meta.env.VITE_API_BASE_URL as string | undefined)?.trim()
  if (!raw) return DEFAULT_BASE
  return raw.replace(/\/$/, '')
}

export function apiUrl(path: string): string {
  const normalized = path.startsWith('/') ? path : `/${path}`
  return `${apiBaseUrl()}/api/v1${normalized}`
}

export class ApiError extends Error {
  status: number

  constructor(status: number, message: string) {
    super(message)
    this.status = status
  }
}

export async function apiFetch<T>(
  path: string,
  options: RequestInit & { token?: string } = {},
): Promise<T> {
  const { token, headers, ...rest } = options
  const res = await fetch(apiUrl(path), {
    ...rest,
    headers: {
      'Content-Type': 'application/json',
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
      ...headers,
    },
  })

  if (!res.ok) {
    let detail = `请求失败 (${res.status})`
    try {
      const body = (await res.json()) as { detail?: string | { msg?: string }[] }
      if (typeof body.detail === 'string') {
        detail = body.detail
      } else if (Array.isArray(body.detail) && body.detail[0]?.msg) {
        detail = body.detail[0].msg
      }
    } catch {
      /* ignore */
    }
    if (res.status === 401 && typeof window !== 'undefined') {
      // 登录接口本身的 401 由页面提示；其它接口清会话并回登录页
      const isLoginCall = path.includes('/auth/login')
      if (!isLoginCall) {
        try {
          localStorage.removeItem('cici_admin_auth')
        } catch {
          /* ignore */
        }
        const base = import.meta.env.BASE_URL || '/'
        const loginUrl = `${base.replace(/\/?$/, '/')}login`
        if (!window.location.pathname.endsWith('/login')) {
          window.location.assign(loginUrl)
        }
      }
    }
    throw new ApiError(res.status, detail)
  }

  if (res.status === 204) return undefined as T
  return (await res.json()) as T
}

/** multipart 上传：不要手动设 Content-Type，交给浏览器带 boundary。 */
export async function apiUpload<T>(
  path: string,
  formData: FormData,
  options: { token?: string; method?: string } = {},
): Promise<T> {
  const { token, method = 'POST' } = options
  const res = await fetch(apiUrl(path), {
    method,
    body: formData,
    headers: {
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
    },
  })

  if (!res.ok) {
    let detail = `请求失败 (${res.status})`
    try {
      const body = (await res.json()) as { detail?: string | { msg?: string }[] }
      if (typeof body.detail === 'string') {
        detail = body.detail
      } else if (Array.isArray(body.detail) && body.detail[0]?.msg) {
        detail = body.detail[0].msg
      }
    } catch {
      /* ignore */
    }
    throw new ApiError(res.status, detail)
  }

  if (res.status === 204) return undefined as T
  return (await res.json()) as T
}
