// The app's one support identity, tied to its PostHog client and signed-in user
import { authApi } from '@/api/auth'
import { isPostHogEnabled, posthog } from '@/lib/posthog'
import { createSupportIdentity, followSignIn } from '@/lib/supportIdentity'
import { useAuthStore } from '@/stores/authStore'

export const supportIdentity = createSupportIdentity(posthog, () => authApi.getSupportIdentity())

// Called once, after initPostHog
export function startSupportIdentity() {
  if (isPostHogEnabled) followSignIn(useAuthStore, supportIdentity)
}
