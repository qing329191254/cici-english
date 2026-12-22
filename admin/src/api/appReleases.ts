import { apiFetch, apiUpload } from './client'

export type AppPlatform = 'android' | 'ios'
export type CompareBy = 'version' | 'build'

export interface AppReleaseConfig {
  platform: AppPlatform
  compare_by: CompareBy
  latest_version: string
  min_version: string
  download_url: string
  title: string
  changelog: string
  enabled: boolean
  updated_at?: string | null
  asc_configured?: boolean | null
  asc_latest_approved_build?: string | null
  asc_public_link?: string | null
  asc_last_sync_at?: string | null
  asc_last_error?: string | null
  asc_latest_build?: string | null
  asc_latest_build_state?: string | null
  ios_force_update?: boolean | null
}

export interface AppReleaseUpdateBody {
  latest_version: string
  min_version: string
  download_url: string
  title: string
  changelog: string
  enabled: boolean
}

export const IOS_FORCE_MIN_MARKER = '__force__'

export function fetchAppReleases(token: string) {
  return apiFetch<AppReleaseConfig[]>('/admin/app-releases', { token })
}

export function saveAppRelease(
  token: string,
  platform: AppPlatform,
  body: AppReleaseUpdateBody,
) {
  return apiFetch<AppReleaseConfig>(`/admin/app-releases/${platform}`, {
    token,
    method: 'PUT',
    body: JSON.stringify(body),
  })
}

export function uploadAndroidApk(token: string, file: File) {
  const form = new FormData()
  form.append('file', file)
  return apiUpload<AppReleaseConfig>('/admin/app-releases/android/apk', form, {
    token,
  })
}

export function refreshIosAsc(token: string) {
  return apiFetch<AppReleaseConfig>('/admin/app-releases/ios/asc-refresh', {
    token,
    method: 'POST',
  })
}