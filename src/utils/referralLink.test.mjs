// Run with: npm test (Node 22.18 or later, which loads the .ts import directly)
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { buildReferralLink } from './referralLink.ts'

const read = (path) => readFileSync(new URL(path, import.meta.url), 'utf8')

test('links to sign-up with the workspace slug', () => {
  assert.equal(buildReferralLink({ slug: 'acme' }), 'https://app.ollisocial.com/signup?ref=acme')
})

test('encodes the slug so it cannot add parameters of its own', () => {
  assert.equal(buildReferralLink({ slug: 'a&by=x#y' }), 'https://app.ollisocial.com/signup?ref=a%26by%3Dx%23y')
})

test('claims no referrer before the workspace has loaded', () => {
  assert.equal(buildReferralLink(null), 'https://app.ollisocial.com/signup')
  assert.equal(buildReferralLink(undefined), 'https://app.ollisocial.com/signup')
})

// Unknown paths redirect to /login, so the link needs a route of its own.
test('points at a route the web app serves', () => {
  const { pathname } = new URL(buildReferralLink({ slug: 'acme' }))
  assert.ok(read('../App.tsx').includes(`<Route path="${pathname}"`), `no route for ${pathname}`)
})

test('is the link the referrals page shows', () => {
  const page = read('../pages/app/referrals/ReferralsPage.tsx')
  assert.match(page, /referralLink = buildReferralLink\(workspace\)/)
})

// Nothing credits a referral, so the page must not say one is.
test('promises no reward and shows no referral counts', () => {
  const page = read('../pages/app/referrals/ReferralsPage.tsx')
  assert.doesNotMatch(page, /earn|discount|Signed Up|Referrals Sent/i)
  assert.match(page, /aren&apos;t tracked or rewarded yet/)
})
