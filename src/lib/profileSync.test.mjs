// Run with: npm test (Node 22.18 or later, which loads the .ts import directly)
import { beforeEach, test } from 'node:test'
import assert from 'node:assert/strict'
import { QueryClient, QueryObserver } from '@tanstack/react-query'
import { profileQueryOptions, storeSavedProfile } from './profileSync.ts'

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

const person = (fields = {}) => ({ id: 'u1', email: 'a@example.com', job_title: 'Old', ...fields })
const storedUser = () => useAuthStore.getState().user
const storeUser = (user) => useAuthStore.getState().setUser(user)

// A request that answers when the test says so
function deferred() {
  let resolve
  const promise = new Promise((done) => { resolve = done })
  return { promise, resolve }
}

let client
beforeEach(() => {
  client = new QueryClient({ defaultOptions: { queries: { retry: false, gcTime: Infinity } } })
  useAuthStore.getState().setAuth(person(), 'token')
})

const read = (fetchProfile) => client.fetchQuery(profileQueryOptions(fetchProfile, storeUser))

test('a profile read replaces the stored user', async () => {
  await read(async () => person({ job_title: 'From the API', ai_instructions: 'Be brief' }))

  assert.equal(storedUser().job_title, 'From the API')
  assert.equal(storedUser().ai_instructions, 'Be brief')
})

test('a component mounting on cached data does not undo a save', async () => {
  const options = { ...profileQueryOptions(async () => person(), storeUser), staleTime: 60_000 }
  await client.fetchQuery(options)
  await storeSavedProfile(client, person({ job_title: 'Saved' }), storeUser)

  const unsubscribe = new QueryObserver(client, options).subscribe(() => {})
  await new Promise(setImmediate)
  unsubscribe()

  assert.equal(storedUser().job_title, 'Saved')
  assert.equal(client.getQueryData(['profile']).job_title, 'Saved')
})

test('a read that left before a save does not undo it', async () => {
  const request = deferred()
  const reading = read(() => request.promise).catch(() => {})

  await storeSavedProfile(client, person({ job_title: 'Saved' }), storeUser)
  request.resolve(person({ job_title: 'Old' }))
  await reading
  await new Promise(setImmediate)

  assert.equal(storedUser().job_title, 'Saved')
  assert.equal(client.getQueryData(['profile']).job_title, 'Saved')
})

test('a read that answers after sign-out stores nobody', async () => {
  const request = deferred()
  const reading = read(() => request.promise).catch(() => {})

  useAuthStore.getState().logout()
  request.resolve(person())
  await reading

  assert.equal(storedUser(), null)
})

test('a profile for another account is not stored', async () => {
  useAuthStore.getState().setAuth(person({ id: 'u2', job_title: 'Second' }), 'token-2')

  await read(async () => person({ job_title: 'First' }))

  assert.equal(storedUser().id, 'u2')
  assert.equal(storedUser().job_title, 'Second')
})
