import posthog from 'posthog-js'
import { keepSupportSession, maskReplayRequest } from '@/lib/support'

const POSTHOG_KEY = import.meta.env.VITE_POSTHOG_KEY as string | undefined
const POSTHOG_HOST = (import.meta.env.VITE_POSTHOG_HOST as string) || 'https://api.ollisocial.com/ingest'

export const isPostHogEnabled = Boolean(POSTHOG_KEY)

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
      blockSelector: '[data-private-inbox]',
      maskAllInputs: false,
      maskInputOptions: { password: true },
      maskCapturedNetworkRequestFn: maskReplayRequest,
    },
    // Loads the Support API behind the /support page
    disable_conversations: false,
    loaded: (ph) => {
      hideSupportBubble()
      // Clear any persisted opt-out from previous dev builds that used the same API key
      if (ph.has_opted_out_capturing()) ph.opt_in_capturing()
      if (import.meta.env.DEV) ph.debug()
    },
  })
}

// The chat bubble is for the marketing site. The app has the /support page, so
// whatever the PostHog project settings say, the default widget is taken down as
// soon as it loads, which also stops its polling. index.css keeps it out of
// sight until then. hide() cannot be called earlier: it does nothing before the
// widget has rendered.
function hideSupportBubble() {
  posthog.on('eventCaptured', (captured: { event?: string }) => {
    if (captured.event !== '$conversations_widget_loaded') return
    // The widget starts polling after it reports that it has loaded
    setTimeout(() => posthog.conversations.hide(), 0)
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

// Spec 17: every product event carries workspace_id, role and plan. Registered
// once per workspace and role, so each capture after it includes them.
export function setAnalyticsContext(context: { workspaceId: string; role: string; plan: string | null }) {
  if (!POSTHOG_KEY) return
  posthog.register({ workspace_id: context.workspaceId, role: context.role, plan: context.plan || 'free' })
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

// Answers true when the page must be loaded again. See keepSupportSession.
export function resetPostHog(): boolean {
  if (!POSTHOG_KEY) return false
  return keepSupportSession(POSTHOG_KEY, localStorage, () => posthog.reset())
}

export { posthog }
