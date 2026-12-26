export type AppLanguage = 'zh' | 'en'
export type AppearanceMode = 'light' | 'dark' | 'system'

export interface Preferences {
  language: AppLanguage
  appearance: AppearanceMode
  activeAIProfileID?: string
  defaultLibraryMemorization?: boolean
}

export interface BootstrapResponse {
  version: string
  dataDir: string
  obsidianConfigured: boolean
  preferences: Preferences
}

export interface AuthStatusResponse {
  authRequired: boolean
  authenticated: boolean
}

export interface AppUpdateInfo {
  currentVersion: string
  latestVersion: string
  hasUpdate: boolean
  releaseUrl: string
  dmgDownloadUrl?: string
  releaseNotes?: string
  publishedAt?: string
  checkedAt: string
}

export class ApiError extends Error {
  status: number
  constructor(status: number, message: string) {
    super(message)
    this.status = status
  }
}

async function request<T>(path: string, init?: RequestInit): Promise<T> {
  const res = await fetch(path, {
    credentials: 'same-origin',
    headers: {
      'Content-Type': 'application/json',
      ...(init?.headers ?? {}),
    },
    ...init,
  })
  const text = await res.text()
  const parsed = text ? JSON.parse(text) : {}
  if (!res.ok) {
    throw new ApiError(res.status, parsed.error || `HTTP ${res.status}`)
  }
  return parsed as T
}

export const api = {
  authStatus: () => request<AuthStatusResponse>('/api/auth/status'),
  unlock: (token: string) =>
    request<{ authenticated: boolean }>('/api/auth/unlock', {
      method: 'POST',
      body: JSON.stringify({ token }),
    }),
  bootstrap: () => request<BootstrapResponse>('/api/bootstrap'),
  checkUpdate: (force = false) =>
    request<AppUpdateInfo>(force ? '/api/app/update-check?force=1' : '/api/app/update-check'),
  updatePreferences: (patch: Partial<Preferences>) =>
    request<{ preferences: Preferences }>('/api/preferences', {
      method: 'PATCH',
      body: JSON.stringify(patch),
    }),
}
