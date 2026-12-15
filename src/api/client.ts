import axios from 'axios'
import type { AxiosError, InternalAxiosRequestConfig } from 'axios'
import { useAuthStore } from '@/stores/authStore'
import { useSubscriptionStore } from '@/stores/subscriptionStore'
import { isSubscriptionRequiredError, workspaceRefFromUrl } from '@/utils/subscription'
import { rememberLinkedPath } from '@/utils/linkedPath'

const API_URL = import.meta.env.VITE_API_URL || 'http://localhost:3000/v1'
const TOKEN_KEY = 'olli_jwt'

export const apiClient = axios.create({
baseURL: API_URL,
headers: {
'Content-Type': 'application/json',
Accept: 'application/json',
},
})

// Request interceptor: attach JWT
apiClient.interceptors.request.use(
(config: InternalAxiosRequestConfig) => {
const token = localStorage.getItem(TOKEN_KEY)
if (token && config.headers) {
config.headers.Authorization = `Bearer ${token}`}
return config
},
(error) => Promise.reject(error)
)

// Response interceptor: handle 401, unwrap data
apiClient.interceptors.response.use(
(response) => {
// Store JWT if returned in Authorization header (login/refresh)
const authHeader = response.headers['authorization']
if (authHeader) {
const token = authHeader.replace('Bearer ', '')
localStorage.setItem(TOKEN_KEY, token)
}
return response
},
(error: AxiosError) => {
if (isSubscriptionRequiredError(error)) {
const ref = workspaceRefFromUrl(error.config?.url)
if (ref) useSubscriptionStore.getState().markBlocked(ref)
}
// A used or expired sign-in code says nothing about the session already stored
if (error.response?.status === 401 && error.config?.url !== '/auth/exchange') {
rememberLinkedPath(window.location)
localStorage.removeItem(TOKEN_KEY)
// Clear Zustand auth state so it stays in sync with localStorage
useAuthStore.getState().logout()
// Only redirect if not already on auth pages
if (!window.location.pathname.startsWith('/login') &&
!window.location.pathname.startsWith('/signup') &&
!window.location.pathname.startsWith('/forgot-password') &&
!window.location.pathname.startsWith('/reset-password') &&
!window.location.pathname.startsWith('/auth/reset-password') &&
!window.location.pathname.startsWith('/auth/confirm') &&
// A shared post preview is public: an expired session there just shows the preview.
!window.location.pathname.startsWith('/p/')) {
window.location.href = '/login'
}
}
return Promise.reject(error)
}
)

// Helper to extract attributes from JSONAPI resource
export function unwrapResource<T>(resource: { id: string; type: string; attributes: T; relationships?: Record<string, unknown> }): T & { id: string } {
return { id: resource.id, ...resource.attributes }
}

// Helper to extract array of resources
export function unwrapResources<T>(resources: { id: string; type: string; attributes: T }[]): (T & { id: string })[] {
return resources.map((r) => ({ id: r.id, ...r.attributes }))
}

interface JsonApiResource {
  id: string
  type: string
  attributes: Record<string, unknown>
  relationships?: Record<string, { data: { id: string; type: string } | { id: string; type: string }[] | null }>
}

// Resolve a JSONAPI resource with its relationships using the included array
export function unwrapResourceWithIncluded<T>(
  resource: JsonApiResource,
  included?: JsonApiResource[]
): T & { id: string } {
  const result: Record<string, unknown> = { id: resource.id, ...resource.attributes }
  const includedMap = new Map<string, JsonApiResource>()
  if (included) {
    for (const inc of included) {
      includedMap.set(`${inc.type}:${inc.id}`, inc)
    }
  }
  if (resource.relationships) {
    for (const [key, rel] of Object.entries(resource.relationships)) {
      if (!rel.data) {
        result[key] = null
      } else if (Array.isArray(rel.data)) {
        result[key] = rel.data.map((ref) => {
          const found = includedMap.get(`${ref.type}:${ref.id}`)
          return found ? { id: found.id, ...found.attributes } : { id: ref.id }
        })
      } else {
        const found = includedMap.get(`${rel.data.type}:${rel.data.id}`)
        result[key] = found ? { id: found.id, ...found.attributes } : { id: rel.data.id }
      }
    }
  }
  return result as T & { id: string }
}

// Resolve an array of JSONAPI resources with their relationships
export function unwrapResourcesWithIncluded<T>(
  resources: JsonApiResource[],
  included?: JsonApiResource[]
): (T & { id: string })[] {
  return resources.map((r) => unwrapResourceWithIncluded<T>(r, included))
}

export function getToken(): string | null {
return localStorage.getItem(TOKEN_KEY)
}

export function setToken(token: string): void {
localStorage.setItem(TOKEN_KEY, token)
}

export function clearToken(): void {
localStorage.removeItem(TOKEN_KEY)
}

