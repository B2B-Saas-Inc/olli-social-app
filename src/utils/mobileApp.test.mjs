import { test } from 'node:test'
import assert from 'node:assert/strict'
import { mobileAppStores } from './mobileApp.ts'

test('a store with no listing address has no link', () => {
  assert.deepEqual(mobileAppStores({}).map((store) => store.url), [null, null])
})

test('uses each store listing once it is set, and ignores anything that is not https', () => {
  const stores = mobileAppStores({
    VITE_IOS_APP_URL: ' https://apps.apple.com/app/id123 ',
    VITE_ANDROID_APP_URL: 'javascript:alert(1)',
  })
  assert.equal(stores[0].url, 'https://apps.apple.com/app/id123')
  assert.equal(stores[1].url, null)
})

test('each store reads naturally in the window', () => {
  assert.deepEqual(mobileAppStores({}).map((store) => store.availability), ['On the App Store', 'On Google Play'])
})
