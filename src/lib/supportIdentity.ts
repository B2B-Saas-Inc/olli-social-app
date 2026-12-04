// PostHog Support identity verification: the API signs the signed-in user's ID,
// and with that hash PostHog finds their tickets from any browser or device.
// Without it, tickets stay with the browser that sent them.
// https://posthog.com/docs/support/widget#identity-verification

export interface SupportIdentity {
  distinct_id: string
  identity_hash: string
}

// The parts of posthog-js that hold the identity
export interface IdentitySdk {
  get_distinct_id(): string
  identify(distinctId: string): void
  setIdentity(distinctId: string, hash: string): void
  clearIdentity(): void
}

export function createSupportIdentity(
  sdk: IdentitySdk,
  fetchIdentity: () => Promise<SupportIdentity | null>
) {
  let userId: string | null = null
  let attempt: Promise<boolean> | null = null
  let isSet = false

  function clear() {
    userId = null
    attempt = null
    if (!isSet) return
    isSet = false
    sdk.clearIdentity()
  }

  function apply(id: string, identity: SupportIdentity): boolean {
    // The API answers for whoever the token names, which is not the user shown
    // while an admin impersonates, or after another tab has signed someone else in
    if (identity.distinct_id !== id) return false
    // setIdentity aliases the ID PostHog holds to the one it is given, which
    // would join two people unless they already match
    if (sdk.get_distinct_id() !== id) sdk.identify(id)
    if (sdk.get_distinct_id() !== id) return false
    sdk.setIdentity(id, identity.identity_hash)
    isSet = true
    return true
  }

  // Answers true once PostHog holds this user's verified identity, and false
  // when support has to go by the browser. A failure is asked about again next
  // time; an API with no identity to give is not.
  function verify(id: string): Promise<boolean> {
    if (id !== userId) clear()
    userId = id
    if (attempt) return attempt

    const mine: Promise<boolean> = fetchIdentity()
      .then((identity) => {
        // Signed out, or someone else signed in, while the request was on its way
        if (attempt !== mine || !identity) return false
        const verified = apply(id, identity)
        if (!verified) attempt = null
        return verified
      })
      .catch((error) => {
        console.warn('[Support] Identity not verified:', error instanceof Error ? error.message : error)
        if (attempt === mine) attempt = null
        return false
      })
    attempt = mine
    return mine
  }

  return { verify, clear }
}

interface SignInState {
  user: { id: string } | null
}

// Keeps the identity in step with the auth store, however the user signed in or
// out: the form, Google, a page load, the sign-out button or an expired session.
export function followSignIn(
  store: {
    getState(): SignInState
    subscribe(listener: (state: SignInState, previous: SignInState) => void): () => void
  },
  identity: { verify(userId: string): Promise<boolean>; clear(): void }
): () => void {
  const follow = (userId: string | undefined) => {
    if (userId) void identity.verify(userId)
    else identity.clear()
  }

  follow(store.getState().user?.id)
  return store.subscribe((state, previous) => {
    if (state.user?.id !== previous.user?.id) follow(state.user?.id)
  })
}
