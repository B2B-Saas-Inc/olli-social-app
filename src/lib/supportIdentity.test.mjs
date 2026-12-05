// Run with: npm test (Node 22.18 or later, which loads the .ts import directly)
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { createSupportIdentity, followSignIn } from './supportIdentity.ts'

const items = new Map()
Object.defineProperty(globalThis, 'localStorage', {
  configurable: true,
  value: {
    getItem: (key) => items.get(key) ?? null,
    setItem: (key, value) => items.set(key, String(value)),
    removeItem: (key) => items.delete(key),
  },
})
const { useAuthStore } = await import('../stores/authStore.ts')

const identityOf = (id) => ({ distinct_id: id, identity_hash: `hash-of-${id}` })

// Stands in for posthog-js, recording what is done to the identity
function fakeSdk(distinctId = 'u1', { identifies = true } = {}) {
  const calls = []
  let current = distinctId
  return {
    calls,
    get_distinct_id: () => current,
    identify: (id) => { calls.push(['identify', id]); if (identifies) current = id },
    setIdentity: (id, hash) => calls.push(['setIdentity', id, hash]),
    clearIdentity: () => calls.push(['clearIdentity']),
  }
}

// An API whose answers arrive when the test says so
function fakeApi() {
  const requests = []
  const fetch = () => new Promise((resolve, reject) => requests.push({ resolve, reject }))
  return { requests, fetch }
}

const settled = () => new Promise(setImmediate)

test('a signed identity is handed to PostHog', async () => {
  const sdk = fakeSdk()
  const identity = createSupportIdentity(sdk, async () => identityOf('u1'))

  assert.equal(await identity.verify('u1'), true)
  assert.deepEqual(sdk.calls, [['setIdentity', 'u1', 'hash-of-u1']])
})

test('PostHog is told who the user is before the identity, so no two people are joined', async () => {
  const sdk = fakeSdk('anonymous')
  const identity = createSupportIdentity(sdk, async () => identityOf('u1'))

  await identity.verify('u1')

  assert.deepEqual(sdk.calls, [['identify', 'u1'], ['setIdentity', 'u1', 'hash-of-u1']])
})

test('no identity is set while PostHog holds another ID', async () => {
  const sdk = fakeSdk('someone-else', { identifies: false })
  const identity = createSupportIdentity(sdk, async () => identityOf('u1'))

  assert.equal(await identity.verify('u1'), false)
  assert.deepEqual(sdk.calls, [['identify', 'u1']])
})

test('an identity for anyone but the signed-in user is refused', async () => {
  const sdk = fakeSdk('admin')
  const identity = createSupportIdentity(sdk, async () => identityOf('customer'))

  assert.equal(await identity.verify('admin'), false)
  assert.deepEqual(sdk.calls, [])
})

test('one sign-in asks once, however many wait on it', async () => {
  const api = fakeApi()
  const identity = createSupportIdentity(fakeSdk(), api.fetch)

  const first = identity.verify('u1')
  const second = identity.verify('u1')
  api.requests[0].resolve(identityOf('u1'))

  assert.deepEqual(await Promise.all([first, second]), [true, true])
  assert.equal(await identity.verify('u1'), true)
  assert.equal(api.requests.length, 1)
})

test('with no secret configured PostHog is left as it was, and not asked again', async () => {
  const sdk = fakeSdk()
  let asked = 0
  const identity = createSupportIdentity(sdk, async () => { asked += 1; return null })

  assert.equal(await identity.verify('u1'), false)
  assert.equal(await identity.verify('u1'), false)
  identity.clear()

  assert.equal(asked, 1)
  assert.deepEqual(sdk.calls, [])
})

test('a request that fails leaves support going by the browser, and is tried again', async (t) => {
  t.mock.method(console, 'warn', () => {})
  const sdk = fakeSdk()
  const api = fakeApi()
  const identity = createSupportIdentity(sdk, api.fetch)

  const first = identity.verify('u1')
  api.requests[0].reject(new Error('Request failed with status code 403'))
  assert.equal(await first, false)

  const second = identity.verify('u1')
  api.requests[1].resolve(identityOf('u1'))
  assert.equal(await second, true)
})

test('signing out clears the identity', async () => {
  const sdk = fakeSdk()
  const identity = createSupportIdentity(sdk, async () => identityOf('u1'))

  await identity.verify('u1')
  identity.clear()
  identity.clear()

  assert.deepEqual(sdk.calls.map(([name]) => name), ['setIdentity', 'clearIdentity'])
})

test('an answer that arrives after sign-out sets nothing', async () => {
  const sdk = fakeSdk()
  const api = fakeApi()
  const identity = createSupportIdentity(sdk, api.fetch)

  const verifying = identity.verify('u1')
  identity.clear()
  api.requests[0].resolve(identityOf('u1'))

  assert.equal(await verifying, false)
  assert.deepEqual(sdk.calls, [])
})

test('another user signing in drops the first identity, and its late answer is ignored', async () => {
  const sdk = fakeSdk()
  const api = fakeApi()
  const identity = createSupportIdentity(sdk, api.fetch)

  const first = identity.verify('u1')
  const second = identity.verify('u2')
  api.requests[1].resolve(identityOf('u2'))
  api.requests[0].resolve(identityOf('u1'))

  assert.deepEqual(await Promise.all([first, second]), [false, true])
  assert.deepEqual(sdk.calls, [['identify', 'u2'], ['setIdentity', 'u2', 'hash-of-u2']])
})

test('the identity follows the auth store through page load, sign-out and sign-in', async () => {
  const sdk = fakeSdk()
  const identity = createSupportIdentity(sdk, async () => identityOf(useAuthStore.getState().user.id))
  const person = (id) => ({ id, email: `${id}@example.com` })
  useAuthStore.getState().setAuth(person('u1'), 'token')

  const stop = followSignIn(useAuthStore, identity)
  await settled()
  useAuthStore.getState().setUser({ ...person('u1'), job_title: 'Refreshed profile' })
  await settled()
  useAuthStore.getState().logout()
  useAuthStore.getState().setAuth(person('u2'), 'token')
  await settled()
  stop()

  assert.deepEqual(sdk.calls, [
    ['setIdentity', 'u1', 'hash-of-u1'],
    ['clearIdentity'],
    ['identify', 'u2'],
    ['setIdentity', 'u2', 'hash-of-u2'],
  ])
})
