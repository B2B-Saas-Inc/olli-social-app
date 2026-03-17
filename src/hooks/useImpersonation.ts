import { useState, useEffect, useCallback, useMemo } from 'react'
import toast from 'react-hot-toast'

const ADMIN_TOKEN_KEY = 'olli_admin_token'
const JWT_KEY = 'olli_jwt'
const META_KEY = 'olli_impersonation_meta'

export interface ImpersonationMeta {
  email: string
  workspaceName: string
  expiresAt: string
  workspaceId: string
}

function getMeta(): ImpersonationMeta | null {
  try {
    const raw = localStorage.getItem(META_KEY)
    if (!raw) return null
    return JSON.parse(raw) as ImpersonationMeta
  } catch {
    return null
  }
}

export function useImpersonation() {
  const [isImpersonating, setIsImpersonating] = useState(
    () => !!localStorage.getItem(ADMIN_TOKEN_KEY)
  )
  const [meta, setMeta] = useState<ImpersonationMeta | null>(getMeta)
  const [timeRemaining, setTimeRemaining] = useState<number>(0)

  // Recalculate time remaining from meta.expiresAt
  const computeRemaining = useCallback(() => {
    if (!meta?.expiresAt) return 0
    const diff = new Date(meta.expiresAt).getTime() - Date.now()
    return Math.max(0, Math.floor(diff / 1000))
  }, [meta?.expiresAt])

  // Poll for impersonation state changes (e.g. another tab stopped it)
  useEffect(() => {
    const check = () => {
      const active = !!localStorage.getItem(ADMIN_TOKEN_KEY)
      setIsImpersonating(active)
      if (active) {
        setMeta(getMeta())
      } else {
        setMeta(null)
      }
    }

    window.addEventListener('storage', check)
    return () => window.removeEventListener('storage', check)
  }, [])

  // Countdown timer
  useEffect(() => {
    if (!isImpersonating || !meta?.expiresAt) {
      setTimeRemaining(0)
      return
    }

    setTimeRemaining(computeRemaining())

    const interval = setInterval(() => {
      const remaining = computeRemaining()
      setTimeRemaining(remaining)

      if (remaining <= 0) {
        clearInterval(interval)
        // Auto-revert on expiry
        const adminToken = localStorage.getItem(ADMIN_TOKEN_KEY)
        if (adminToken) {
          localStorage.setItem(JWT_KEY, adminToken)
          localStorage.removeItem(ADMIN_TOKEN_KEY)
          localStorage.removeItem(META_KEY)
          toast.error('Impersonation session expired. Restored admin session.')
          window.location.href = '/superadmin/workspaces'
        }
      }
    }, 1000)

    return () => clearInterval(interval)
  }, [isImpersonating, meta?.expiresAt, computeRemaining])

  const stopImpersonating = useCallback(() => {
    const adminToken = localStorage.getItem(ADMIN_TOKEN_KEY)
    if (adminToken) {
      localStorage.setItem(JWT_KEY, adminToken)
    }
    localStorage.removeItem(ADMIN_TOKEN_KEY)
    localStorage.removeItem(META_KEY)
    toast.success('Impersonation ended. Restored admin session.')
    window.location.href = '/superadmin/workspaces'
  }, [])

  const formattedTime = useMemo(() => {
    const mins = Math.floor(timeRemaining / 60)
    const secs = timeRemaining % 60
    return `${mins.toString().padStart(2, '0')}:${secs.toString().padStart(2, '0')}`
  }, [timeRemaining])

  return {
    isImpersonating,
    impersonatedUser: meta?.email ?? null,
    workspaceName: meta?.workspaceName ?? null,
    workspaceId: meta?.workspaceId ?? null,
    timeRemaining,
    formattedTime,
    stopImpersonating,
  }
}
