import posthog from 'posthog-js'

const POSTHOG_KEY = import.meta.env.VITE_POSTHOG_KEY as string | undefined
const POSTHOG_HOST = (import.meta.env.VITE_POSTHOG_HOST as string) || 'https://api.ollisocial.com/ingest'

// Requests to these hosts carry the PostHog session and distinct IDs, so server
// errors, logs and events link back to the session replay.
function apiHosts(): string[] {
  const apiUrl = (import.meta.env.VITE_API_URL as string) || 'http://localhost:3000/v1'
  return [new URL(apiUrl, window.location.origin).hostname]
}

export function initPostHog() {
  if (!POSTHOG_KEY) return

  posthog.init(POSTHOG_KEY, {
    api_host: POSTHOG_HOST,
    ui_host: 'https://us.posthog.com',
    capture_pageview: true,
    capture_pageleave: true,
    capture_exceptions: true,
    __add_tracing_headers: apiHosts(),
    session_recording: {
      maskAllInputs: false,
      maskInputOptions: { password: true },
    },
    disable_conversations: false,
    loaded: (ph) => {
      // Hide default widget — we use custom UI at /support
      ph.conversations?.hide?.()
      // Clear any persisted opt-out from previous dev builds that used the same API key
      if (ph.has_opted_out_capturing()) ph.opt_in_capturing()
      if (import.meta.env.DEV) ph.debug()
    },
  })
}

export function identifyUser(user: {
  id: string
  email: string
  display_name: string | null
  superadmin: boolean
}) {
  if (!POSTHOG_KEY) return
  posthog.identify(user.id, {
    email: user.email,
    name: user.display_name,
    superadmin: user.superadmin,
  })
}

export function setWorkspaceGroup(
  workspaceId: string,
  workspaceName: string,
  plan: string | null
) {
  if (!POSTHOG_KEY) return
  posthog.group('workspace', workspaceId, {
    name: workspaceName,
    plan: plan || 'free',
  })
}

export function trackEvent(event: string, properties?: Record<string, unknown>) {
  if (!POSTHOG_KEY) return
  posthog.capture(event, properties)
}

// For errors a React boundary catches, which exception autocapture cannot see.
export function captureError(error: unknown, properties?: Record<string, unknown>) {
  if (!POSTHOG_KEY) return
  posthog.captureException(error, properties)
}

export function resetPostHog() {
  if (!POSTHOG_KEY) return
  posthog.reset()
}

export { posthog }
