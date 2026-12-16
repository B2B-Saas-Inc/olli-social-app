// Run with: npm test (Node 22.18 or later, which loads the .ts import directly)
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { countedText, findLinks, linkPlan, linksIn, refusal, previewValues, rememberShortLinkSettings, shortenedText, taggedUrl } from './shortLinks.ts'
import { fromDraftFields, problemsFor, requirementsFor, toDraftFields } from './composer.ts'

// The same cases spec/services/short_links/links_spec.rb runs.
const cases = JSON.parse(readFileSync(new URL('../../spec/fixtures/short_links/links.json', import.meta.url), 'utf8'))
for (const { text, links } of cases) {
  test(`finds ${JSON.stringify(links)} in ${JSON.stringify(text)}`, () => {
    assert.deepEqual(findLinks(text).map((link) => link.url), links)
  })
}

const settings = {
  enabled: true, default_host: 'olli.link', host: 'olli.link', shorten_by_default: true, domain_id: null,
  utm: {
    utm_source: { value: '{network_company}', override: false }, utm_medium: { value: 'organic', override: false },
    utm_campaign: { value: '{campaign}', override: false }, utm_content: { value: '{post_id}', override: false },
    utm_source_platform: { value: '{network}', override: false },
  },
  utm_fields: {}, branded_domains_allowed: false,
}

test('leaves links long that cannot be shortened', () => {
  assert.equal(refusal('http://localhost:3000/x'), 'not_public')
  assert.equal(refusal('http://192.168.1.10/admin'), 'not_public')
  assert.equal(refusal('https://intranet/x'), 'not_public')
  assert.equal(refusal('https://user:pw@example.com/'), 'not_public')
  assert.equal(refusal('https://olli.link/abc1234', ['olli.link']), 'already_short')
  assert.equal(refusal(`https://example.com/${'a'.repeat(2100)}`), 'too_long')
  assert.equal(refusal('https://example.com/pricing'), null)
})

test('counts a shortened link at the short length, as the server does', () => {
  const plan = linkPlan(settings)
  assert.equal(countedText('See https://example.com/a/very/long/path and http://localhost/x', plan),
    'See https://olli.link/xxxxxxx and http://localhost/x')
})

test('follows the post: off, or a link left long', () => {
  assert.equal(linkPlan(settings, { shorten: false, skip: [] }).active, false)
  const plan = linkPlan(settings, { skip: ['https://example.com/a'] })
  assert.deepEqual(linksIn(['https://example.com/a https://example.com/b'], plan),
    [{ url: 'https://example.com/a', reason: 'skipped' }, { url: 'https://example.com/b', reason: null }])
})

test('shortens on every network, Instagram included, and nothing without a short domain', () => {
  assert.equal(linkPlan(settings).active, true)
  assert.equal(linkPlan({ ...settings, enabled: false, host: null }).active, false)
})

test('tags the destination, keeping UTM values already in it', () => {
  const url = taggedUrl('https://example.com/p?utm_source=newsletter', settings.utm, { network: 'instagram', network_company: 'meta', campaign: 'Spring Launch' })
  const params = new URL(url).searchParams
  assert.equal(params.get('utm_source'), 'newsletter')
  assert.equal(params.get('utm_campaign'), 'spring-launch')
  assert.equal(params.get('utm_source_platform'), 'instagram')
  assert.ok(url.includes('utm_content={post_id}'))
})

test('Compose checks a post at its shortened length, unless the post leaves links long', () => {
  rememberShortLinkSettings(settings)
  const post = `${'w'.repeat(440)} https://example.com/${'p'.repeat(60)}`
  assert.deepEqual(problemsFor('threads', [post], null), [])
  assert.equal(problemsFor('threads', [post], null, { shorten: false, skip: [] }).length, 1)
  assert.ok(requirementsFor('linkedin', ['See https://example.com/a'], null)
    .some((r) => r.label === 'Links' && r.detail.includes('olli.link')))
  rememberShortLinkSettings(null)
})

test('a draft keeps the post\'s link choices', () => {
  const state = { text: 'https://example.com/a', media: null, versions: {}, links: { shorten: false, skip: ['https://example.com/a'] } }
  const fields = toDraftFields(state)
  assert.deepEqual(fields.link_settings, state.links)
  assert.deepEqual(fromDraftFields(fields, new Map()), state)
})

test('a post\'s own UTM values sit over the workspace\'s, and unknown fields are caught', async () => {
  const { effectiveUtm, unknownFields } = await import('./shortLinks.ts')
  const utm = effectiveUtm({ ...settings, utm: { ...settings.utm, utm_id: { value: '{link_id}', override: false } } },
    { skip: [], utm: { utm_medium: { value: 'paid-social', override: true } } })
  assert.equal(utm.utm_medium.value, 'paid-social')
  assert.equal(utm.utm_source.value, '{network_company}')
  const url = taggedUrl('https://example.com/?utm_medium=email', utm, { network: 'x', network_company: 'x', link_id: 'abc-123' })
  assert.equal(new URL(url).searchParams.get('utm_medium'), 'paid-social')
  assert.equal(new URL(url).searchParams.get('utm_id'), 'abc-123')
  assert.deepEqual(unknownFields('{network}-{secret}', { network: '' }), ['secret'])
})

test('a draft keeps the post\'s own UTM values', () => {
  const links = { skip: [], utm: { utm_campaign: { value: 'launch', override: true } } }
  const fields = toDraftFields({ text: 'x', media: null, versions: {}, links })
  assert.deepEqual(fromDraftFields(fields, new Map()).links, links)
})

test('fills a preview with what Compose knows, and marks what only publishing sets', () => {
  const context = { workspace: 'acme', author: 'Jane Doe', campaign: { id: 'c1', title: 'Spring Launch' }, accounts: [{ platform: 'linkedin', name: 'Acme Inc' }] }
  const utm = Object.fromEntries(Object.entries({
    utm_source: '{network_company}', utm_campaign: '{campaign}', utm_content: '{post_id}', utm_term: '{account}', utm_id: '{link_id}',
  }).map(([name, value]) => [name, { value, override: false }]))
  const params = new URL(taggedUrl('https://example.com/', utm, previewValues(context, 'linkedin'))).searchParams
  assert.deepEqual(Object.fromEntries(params), {
    utm_source: 'linkedin', utm_campaign: 'spring-launch', utm_content: 'set-when-published', utm_term: 'acme-inc', utm_id: 'set-when-published',
  })

  // No campaign: left out, as the server leaves it out. The original goes to several networks.
  const original = new URL(taggedUrl('https://example.com/', utm, previewValues({ ...context, campaign: undefined }, null))).searchParams
  assert.equal(original.has('utm_campaign'), false)
  assert.equal(original.get('utm_source'), 'per-network')
})

test('shows each short link in the post preview, or its shape while it is being made', () => {
  const text = 'See https://example.com/a/long/path and https://example.com/kept'
  const plan = linkPlan(settings, { skip: ['https://example.com/kept'] })
  assert.equal(shortenedText(text, plan), `See https://${settings.host}/••••••• and https://example.com/kept`)
  assert.equal(shortenedText(text, linkPlan(settings, { shorten: false, skip: [] })), text)
  const known = { 'https://example.com/a/long/path': `https://${settings.host}/abc1234`, 'https://example.com/kept': 'https://unused' }
  assert.equal(shortenedText(text, plan, known), `See https://${settings.host}/abc1234 and https://example.com/kept`)
})
