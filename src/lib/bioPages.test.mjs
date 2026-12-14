// Run with: npm test (Node 22.18 or later, which loads the .ts import directly)
import { test } from 'node:test'
import assert from 'node:assert/strict'
import {
  BIO_PRESETS, addressFor, fromLocalInput, handleProblem, moveId, percent, scheduleState, signupProblems, toLocalInput, webhookProblem,
} from './bioPages.ts'

function luminance(hex) {
  const [r, g, b] = hex.replace('#', '').match(/../g).map((pair) => parseInt(pair, 16) / 255)
  const lin = (c) => (c <= 0.03928 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4)
  return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
}
const contrast = (a, b) => {
  const [hi, lo] = [luminance(a), luminance(b)].sort((x, y) => y - x)
  return (hi + 0.05) / (lo + 0.05)
}

test('every palette reads at WCAG AA, as the server draws it', () => {
  for (const [name, p] of Object.entries(BIO_PRESETS)) {
    assert.ok(contrast(p.text, p.bg) >= 4.5, `${name} text`)
    assert.ok(contrast(p.muted, p.bg) >= 4.5, `${name} muted`)
    assert.ok(contrast(p.button_text, p.button_bg) >= 4.5, `${name} button`)
    assert.ok(contrast(p.highlight_text, p.highlight_bg) >= 4.5, `${name} highlight`)
  }
})

test('handles are checked before the server is asked', () => {
  assert.equal(handleProblem('acme-co'), null)
  assert.equal(handleProblem('@Acme_Co'), null)
  assert.match(handleProblem('ab'), /3 to 30/)
  assert.match(handleProblem('a'.repeat(31)), /3 to 30/)
  assert.match(handleProblem('acme.co'), /letters/)
  assert.match(handleProblem('-acme'), /letters/)
})

test('the address for each network carries its source tag', () => {
  const page = { url: 'https://bio.ollisocial.com/acme' }
  assert.equal(addressFor(page, 'instagram'), 'https://bio.ollisocial.com/acme?s=ig')
  assert.equal(addressFor(page, 'tiktok'), 'https://bio.ollisocial.com/acme?s=tiktok')
  assert.equal(addressFor(page, 'whatsapp'), 'https://bio.ollisocial.com/acme')
  assert.equal(addressFor({ url: null }, 'instagram'), null)
  assert.equal(addressFor({ url: 'https://go.acme.com/' }, 'instagram'), 'https://go.acme.com/?s=ig')
})

test('moving an item keeps the rest in order', () => {
  assert.deepEqual(moveId(['a', 'b', 'c', 'd'], 0, 2), ['b', 'c', 'a', 'd'])
  assert.deepEqual(moveId(['a', 'b', 'c'], 2, 0), ['c', 'a', 'b'])
  assert.deepEqual(moveId(['a', 'b'], 1, 1), ['a', 'b'])
  assert.deepEqual(moveId(['a', 'b'], 0, 5), ['a', 'b'])
})

test('a schedule is live, upcoming or ended', () => {
  const now = Date.parse('2026-12-10T12:00:00Z')
  assert.equal(scheduleState({ starts_at: null, ends_at: null }, now), 'live')
  assert.equal(scheduleState({ starts_at: '2026-12-11T00:00:00Z', ends_at: null }, now), 'upcoming')
  assert.equal(scheduleState({ starts_at: null, ends_at: '2026-12-09T00:00:00Z' }, now), 'ended')
  assert.equal(scheduleState({ starts_at: '2026-12-09T00:00:00Z', ends_at: '2026-12-11T00:00:00Z' }, now), 'live')
})

test('local date inputs round-trip', () => {
  assert.equal(toLocalInput(null), '')
  assert.equal(fromLocalInput(''), null)
  const iso = '2026-12-10T12:30:00.000Z'
  assert.equal(fromLocalInput(toLocalInput(iso)), iso)
})

test('percent never divides by zero', () => {
  assert.equal(percent(1, 4), '25%')
  assert.equal(percent(1, 0), '0%')
})

import { buttonLook, contrast as contrastOf, fontStack, highlightLook, mix, paletteFor, profileOnPage, tint } from './bioPages.ts'

test('colour working agrees with the server', () => {
  assert.equal(contrastOf('#000000', '#FFFFFF'), 21)
  assert.equal(mix('#000000', '#FFFFFF', 0.5), '#808080')
  assert.equal(tint(BIO_PRESETS.light), mix('#111827', '#FFFFFF', 0.08))
})

test('a wash that would hide the text is left out', () => {
  // Mid-tone background with black text right at 4.5:1: any darkening breaks it.
  const colors = { ...BIO_PRESETS.light, bg: '#767676', text: '#000000' }
  assert.equal(tint(colors), '#767676')
})

test('each button style has its own look', () => {
  const colors = BIO_PRESETS.light
  assert.equal(buttonLook(colors, 'outline').fill, 'transparent')
  assert.equal(buttonLook(colors, 'solid').fill, colors.button_bg)
  assert.match(buttonLook(colors, 'shadow').shadow, /^4px 4px 0 #/)
  assert.equal(buttonLook(colors, 'soft').edge, 'transparent')
})

test('the brand palette is used once the kit is set up, and the default look before', () => {
  const brand = { configured: true, logo_url: null, fonts: { heading: 'Inter', body: 'Inter' }, colors: { ...BIO_PRESETS.dark, label: 'Your brand' } }
  assert.equal(paletteFor('brand', brand).bg, BIO_PRESETS.dark.bg)
  assert.equal(paletteFor('brand', { ...brand, configured: false }).bg, BIO_PRESETS.light.bg)
  assert.equal(paletteFor('warm', brand).bg, BIO_PRESETS.warm.bg)
})

test('a brand font comes first, then system fonts of its kind', () => {
  assert.match(fontStack('Playfair Display'), /^"Playfair Display",Georgia/)
  assert.match(fontStack('Lora', 'serif'), /^"Lora",Georgia/)
  assert.match(fontStack('Acme Sans', 'sans-serif'), /^"Acme Sans",system-ui/)
  assert.match(fontStack(undefined), /^system-ui/)
})

test('a highlighted link is always different from an ordinary one, and readable', () => {
  for (const [name, palette] of Object.entries(BIO_PRESETS)) {
    for (const style of ['solid', 'outline', 'soft', 'shadow']) {
      const look = highlightLook(palette, style)
      const against = style === 'solid' || style === 'shadow' ? palette.button_bg : palette.bg
      assert.ok(contrastOf(look.text, look.fill) >= 4.5, `${name} ${style} text`)
      assert.ok(contrastOf(look.fill, against) >= 2, `${name} ${style} differs`)
    }
  }
})

test('the accent being the button colour falls back to the text colour', () => {
  const colors = { ...BIO_PRESETS.warm, button_bg: '#EE7755', highlight_bg: '#EE7755', text: '#222222', bg: '#F5F1EA' }
  assert.equal(highlightLook(colors, 'solid').fill, '#222222')
})

test('a profile is on the page when its network and address match', () => {
  const items = [
    { kind: 'social', network: 'instagram', url: 'https://www.instagram.com/acme/' },
    { kind: 'link', network: null, url: 'https://x.com/acme' },
  ]
  assert.equal(profileOnPage(items, { network: 'instagram', url: 'https://www.instagram.com/ACME' }), true)
  assert.equal(profileOnPage(items, { network: 'instagram', url: 'https://www.instagram.com/other' }), false)
  assert.equal(profileOnPage(items, { network: 'x', url: 'https://x.com/acme' }), false, 'a plain link is not a profile icon')
  assert.equal(profileOnPage(items, { network: 'instagram', url: null }), true, 'no address known: the network is enough')
  assert.equal(profileOnPage(items, { network: 'linkedin', url: null }), false)
})

test('the sign-up form checks a name and email before it is sent', () => {
  assert.deepEqual(signupProblems('Sam Visitor', 'sam@example.com'), {})
  assert.deepEqual(signupProblems(' Sam ', ' sam@example.co.uk '), {})
  assert.match(signupProblems('', 'sam@example.com').name, /name/i)
  assert.match(signupProblems('   ', 'sam@example.com').name, /name/i)
  assert.match(signupProblems('x'.repeat(101), 'sam@example.com').name, /too long/)
  assert.match(signupProblems('Sam', '').email, /email/i)
  for (const bad of ['sam', 'sam@', '@example.com', 'sam@example', 'sam@example.c', 'a b@example.com', 'sam@exa mple.com', 'a@b@example.com', 'sam,x@example.com']) {
    assert.ok(signupProblems('Sam', bad).email, bad)
  }
  assert.ok(signupProblems('Sam', `${'a'.repeat(250)}@example.com`).email)
})

test('a webhook address must be a plain https one, and blank turns it off', () => {
  assert.equal(webhookProblem(''), null)
  assert.equal(webhookProblem('   '), null)
  assert.equal(webhookProblem('https://hooks.example.com/in?key=1'), null)
  assert.equal(webhookProblem('https://hooks.example.com:443/in'), null)
  assert.match(webhookProblem('http://hooks.example.com/in'), /https/)
  assert.match(webhookProblem('hooks.example.com/in'), /web address/)
  assert.match(webhookProblem('https://user:pw@hooks.example.com/in'), /username/)
  assert.match(webhookProblem('https://hooks.example.com:8443/in'), /port/)
  assert.match(webhookProblem(`https://hooks.example.com/${'a'.repeat(2100)}`), /too long/)
})
