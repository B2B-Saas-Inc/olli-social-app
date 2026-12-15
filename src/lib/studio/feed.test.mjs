// Run with: npm test. Filling templates from RSS items, and fitting what they
// bring to the design's boxes and safe area.
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { clipText, DEFAULT_CAPTION_BIND, feedValues, fillTokens, FEED_TOKENS, formatDate, hasTokens, tokensIn } from './feed.ts'
import { feedItemIdOf, imageFor, imageKey, imagesNeeded, isHidden, normalizeValues, textFor } from './fill.ts'
import { contentBox, drawTemplate, fitImage, safeRect } from './draw.ts'
import { layoutText } from './textLayout.ts'
import { themeFor } from './style.ts'

const ITEM = '0f0e0d0c-0b0a-4909-8807-060504030201'
const SAMPLE = '11111111-2222-3333-4444-555555555555'
const palette = { primary: '#2563EB', secondary: '#0F172A', accent: '#F59E0B', text: '#111111', background: '#FFFFFF' }
const fonts = { heading: 'Inter', body: 'Inter' }

const item = (overrides = {}) => ({
  id: ITEM,
  feed_id: 'feed-1',
  feed_name: 'Olli Blog',
  title: '  Five   ways to plan a launch  ',
  description: 'A short guide to planning the week before a launch, with a checklist.',
  link: 'https://blog.example/launch',
  author: 'Ann Lee',
  published_at: '2026-12-08T15:30:00Z',
  has_image: true,
  ...overrides,
})

const textStyle = { font: 'heading', size: 80, min_size: 40, weight: 700, italic: false, color: 'palette.text', align: 'left', vertical_align: 'top', line_height: 1.1, letter_spacing: 0, transform: 'none', max_lines: 3 }

const template = () => ({
  schema_version: 1,
  canvas: { width: 1080, height: 1080, background: { type: 'solid', color: 'palette.background' } },
  palette,
  fonts,
  caption: { text: 'Template caption', field: 'caption' },
  layers: [
    { id: 'photo', type: 'image', x: 0, y: 0, width: 1080, height: 600, rotation: 0, opacity: 1, field: 'photo', fit: 'cover', radius: 0, asset_id: SAMPLE, bind: '{{image}}' },
    { id: 'title', type: 'text', x: 60, y: 640, width: 960, height: 260, rotation: 0, opacity: 1, field: 'headline', text: 'Sample headline', bind: '{{title}}', style: textStyle },
    { id: 'byline', type: 'text', x: 60, y: 940, width: 960, height: 60, rotation: 0, opacity: 1, field: 'byline', text: 'By the team', bind: 'By {{author}} · {{published_at}}', if_empty: 'hide', style: { ...textStyle, size: 32, min_size: 24, max_lines: 1 } },
    { id: 'kicker', type: 'text', x: 60, y: 20, width: 960, height: 60, rotation: 0, opacity: 1, field: 'kicker', text: 'NEWS', bind: '{{category}}', style: { ...textStyle, size: 32, min_size: 24 } },
    { id: 'note', type: 'text', x: 60, y: 1000, width: 960, height: 60, rotation: 0, opacity: 1, field: 'note', text: 'Typed by hand', style: { ...textStyle, size: 32, min_size: 24 } },
  ],
  fields: [
    { key: 'photo', label: 'Photo', kind: 'image' },
    { key: 'headline', label: 'Headline', kind: 'text', max_chars: 30 },
    { key: 'byline', label: 'Byline', kind: 'text', max_chars: 80 },
    { key: 'kicker', label: 'Kicker', kind: 'text', max_chars: 20 },
    { key: 'note', label: 'Note', kind: 'text', max_chars: 40 },
    { key: 'caption', label: 'Post text', kind: 'long_text', max_chars: 2000 },
  ],
})

const mono = (text, size) => Array.from(text).length * size * 0.5

// ── Tokens ──

test('every documented token is known, and image is the only picture token', () => {
  assert.deepEqual(FEED_TOKENS.map((t) => t.token), ['title', 'description', 'link', 'author', 'published_at', 'feed_name', 'image'])
})

test('tokens are found whatever their case and spacing', () => {
  assert.deepEqual(tokensIn('{{Title}} by {{ author }} {{nope}}'), ['title', 'author', 'nope'])
  assert.equal(hasTokens('no tokens {here}'), false)
  assert.equal(hasTokens(undefined), false)
})

test('filling replaces each token, tidies whitespace and lists what was missing', () => {
  const filled = fillTokens('{{title}} — {{feed_name}}', item())
  assert.deepEqual(filled, { text: 'Five ways to plan a launch — Olli Blog', missing: [], filled: 2 })

  const gaps = fillTokens('By {{author}} {{unknown}}', item({ author: null }))
  assert.deepEqual(gaps, { text: '', missing: ['author', 'unknown'], filled: 0 })
})

test('an empty token is left out with its separator or label', () => {
  const dated = { locale: 'en-US', timeZone: 'UTC' }
  const noAuthor = item({ author: null })
  const cases = [
    ['{{published_at}} • {{author}}', 'Dec 8, 2026'],
    ['{{author}} • {{published_at}}', 'Dec 8, 2026'],
    ['By {{author}} · {{published_at}}', 'Dec 8, 2026'],
    ['{{published_at}} by {{author}}', 'Dec 8, 2026'],
    ['{{feed_name}} · {{author}} · {{published_at}}', 'Olli Blog · Dec 8, 2026'],
    ['{{title}}, {{author}}!', 'Five ways to plan a launch!'],
  ]
  for (const [bind, text] of cases) {
    const filled = fillTokens(bind, noAuthor, dated)
    assert.equal(filled.text, text, bind)
    assert.deepEqual(filled.missing, ['author'], bind)
  }
})

test('the date is formatted for people, in the given locale and time zone', () => {
  assert.equal(formatDate('2026-12-08T15:30:00Z', { locale: 'en-US', timeZone: 'UTC' }), 'Dec 8, 2026')
  assert.equal(formatDate('2026-12-09T02:00:00Z', { locale: 'en-GB', timeZone: 'America/New_York' }), '8 Dec 2026')
  assert.equal(formatDate('not a date'), '')
  assert.equal(formatDate(null), '')
})

test('clipping stops at a word near the limit and ends with an ellipsis', () => {
  assert.equal(clipText('Short', 30), 'Short')
  assert.equal(clipText('Five ways to plan a launch week, step by step', 30), 'Five ways to plan a launch…')
  assert.equal(Array.from(clipText('x'.repeat(50), 10)).length, 10)
  assert.equal(clipText('Grüße aus Köln, wir sehen uns', 12), 'Grüße aus…')
})

// ── Filling a template ──

test('bound fields take the item; unbound ones keep what the person typed', () => {
  const fill = feedValues(template(), item(), { note: 'Kept', headline: 'Old' }, { locale: 'en-US', timeZone: 'UTC' })
  assert.deepEqual(fill.values.photo, { feed_item_id: ITEM })
  assert.equal(fill.values.headline, 'Five ways to plan a launch')
  assert.equal(fill.values.byline, 'By Ann Lee · Dec 8, 2026')
  assert.equal(fill.values.note, 'Kept')
  assert.deepEqual(fill.filled.sort(), ['byline', 'caption', 'headline', 'photo'])
})

test('long feed text is cut to the field length at a word', () => {
  const fill = feedValues(template(), item({ title: 'An unusually long headline that will not fit the field' }))
  assert.equal(fill.values.headline, 'An unusually long headline…')
  assert.ok(Array.from(fill.values.headline).length <= 30)
})

test('an unknown token falls back to the template sample', () => {
  const fill = feedValues(template(), item())
  assert.equal(fill.values.kicker, 'NEWS')
  assert.deepEqual(fill.missing.find((m) => m.key === 'kicker'), { key: 'kicker', label: 'Kicker', tokens: ['category'], shows: 'sample' })
})

test('a field with some tokens empty shows the rest and says what it left out', () => {
  const fill = feedValues(template(), item({ author: '  ' }), {}, { locale: 'en-US', timeZone: 'UTC' })
  assert.equal(fill.values.byline, 'Dec 8, 2026')
  assert.ok(fill.filled.includes('byline'))
  assert.deepEqual(fill.missing.find((m) => m.key === 'byline'), { key: 'byline', label: 'Byline', tokens: ['author'], shows: 'rest' })
})

test('an empty field hides the layer when the template says so', () => {
  const fill = feedValues(template(), item({ author: '  ', published_at: null }))
  assert.deepEqual(fill.values.byline, { hidden: true })
  assert.equal(fill.missing.find((m) => m.key === 'byline').shows, 'hidden')
})

test('an item without a picture shows the template picture, or none', () => {
  const withSample = feedValues(template(), item({ has_image: false }))
  assert.deepEqual(withSample.values.photo, { asset_id: SAMPLE })

  const definition = template()
  delete definition.layers[0].asset_id
  const without = feedValues(definition, item({ has_image: false }), { photo: { feed_item_id: 'stale' } })
  assert.equal('photo' in without.values, false)
})

test('the post text follows the caption binding, or the title by default', () => {
  assert.equal(DEFAULT_CAPTION_BIND, '{{title}}')
  assert.equal(feedValues(template(), item()).values.caption, 'Five ways to plan a launch')

  const definition = { ...template(), caption: { text: 'x', field: 'caption', bind: '{{description}}' } }
  assert.match(feedValues(definition, item()).values.caption, /^A short guide/)
})

test('a second item replaces the first, including a hidden layer coming back', () => {
  const first = feedValues(template(), item({ author: null }))
  const second = feedValues(template(), item({ id: SAMPLE, title: 'Next', author: 'Bo' }), first.values, { locale: 'en-US', timeZone: 'UTC' })
  assert.equal(second.values.headline, 'Next')
  assert.equal(second.values.byline, 'By Bo · Dec 8, 2026')
  assert.deepEqual(second.values.photo, { feed_item_id: SAMPLE })
})

// ── Values and images ──

test('feed pictures and hidden layers survive normalising; other shapes do not', () => {
  const values = normalizeValues(template(), {
    photo: { feed_item_id: ITEM }, byline: { hidden: true }, headline: { feed_item_id: ITEM }, kicker: { asset_id: 'bad' },
  })
  assert.deepEqual(values, { photo: { feed_item_id: ITEM }, byline: { hidden: true } })
  assert.equal(isHidden(values.byline), true)
})

test('feed pictures get their own image key, apart from Library ids', () => {
  assert.equal(imageKey({ feed_item_id: ITEM }), `feed:${ITEM}`)
  assert.equal(imageKey({ asset_id: SAMPLE }), SAMPLE)
  assert.equal(feedItemIdOf(`feed:${ITEM}`), ITEM)
  assert.equal(feedItemIdOf(SAMPLE), null)

  const theme = { logoAssetId: null }
  const photo = template().layers[0]
  assert.equal(imageFor(photo, { photo: { feed_item_id: ITEM } }, theme), `feed:${ITEM}`)
  assert.equal(imageFor(photo, { photo: { hidden: true } }, theme), null)
  assert.deepEqual(imagesNeeded(template(), { photo: { hidden: true } }, theme), [])
  assert.equal(textFor(template().layers[2], { byline: { hidden: true } }), '')
})

// ── Fitting ──

test('the safe area trims a layer to the part inside it, unless the layer opts out', () => {
  const canvas = { width: 1000, height: 1000, safe_area: { top: 100, right: 50, bottom: 200, left: 50 } }
  assert.deepEqual(safeRect(canvas), { x: 50, y: 100, width: 900, height: 700 })
  assert.deepEqual(contentBox({ type: 'text', x: 0, y: 0, width: 1000, height: 300 }, canvas), { x: 50, y: 100, width: 900, height: 200 })
  assert.deepEqual(contentBox({ type: 'image', x: 0, y: 0, width: 1000, height: 300, ignore_safe_area: true }, canvas), { x: 0, y: 0, width: 1000, height: 300 })
  assert.deepEqual(contentBox({ type: 'text', x: 0, y: 900, width: 100, height: 50 }, canvas), { x: 50, y: 900, width: 50, height: 0 })
  assert.deepEqual(contentBox({ type: 'text', x: 0, y: 0, width: 10, height: 10 }, { width: 1000, height: 1000 }), { x: 0, y: 0, width: 10, height: 10 })
})

test('text shrinks to the largest size that fits, never below the minimum', () => {
  const style = { size: 80, min_size: 20, line_height: 1, letter_spacing: 0, max_lines: 0 }
  const layout = layoutText({ text: 'Five ways to plan a launch week', style, width: 600, height: 120, measure: mono })
  assert.equal(layout.truncated, false)
  assert.ok(layout.lines.length * layout.lineHeight <= 120.5)
  // The search stops within half a pixel of the limit: half a pixel bigger no longer fits.
  const bigger = layoutText({ text: 'Five ways to plan a launch week', style: { ...style, size: layout.size + 0.5, min_size: layout.size + 0.5 }, width: 600, height: 120, measure: mono })
  assert.equal(bigger.truncated, true)
  assert.ok(layout.size >= 20 && layout.size < 80)
})

test('text that cannot fit at the minimum wraps, then ends in an ellipsis', () => {
  const style = { size: 40, min_size: 30, line_height: 1, letter_spacing: 0, max_lines: 2 }
  const layout = layoutText({ text: 'word '.repeat(40), style, width: 300, height: 1000, measure: mono })
  assert.equal(layout.size, 30)
  assert.equal(layout.lines.length, 2)
  assert.equal(layout.truncated, true)
  assert.match(layout.lines[1], /…$/)
  assert.ok(mono(layout.lines[1], 30) <= 300)
})

test('cover keeps the focal point in view; contain places the picture by it', () => {
  // A wide picture in a square: cover crops left and right.
  assert.deepEqual(fitImage('cover', 400, 100, 0, 0, 100, 100, { x: 0, y: 0.5 }), [0, 0, 100, 100, 0, 0, 100, 100])
  assert.deepEqual(fitImage('cover', 400, 100, 0, 0, 100, 100, { x: 1, y: 0.5 }), [300, 0, 100, 100, 0, 0, 100, 100])
  assert.deepEqual(fitImage('cover', 400, 100, 0, 0, 100, 100, { x: 0.25, y: 0.5 }), [50, 0, 100, 100, 0, 0, 100, 100])
  // Centre by default.
  assert.deepEqual(fitImage('cover', 400, 100, 0, 0, 100, 100), [150, 0, 100, 100, 0, 0, 100, 100])
  // Contain: the picture is 100 x 25, placed at the top when focus y is 0.
  assert.deepEqual(fitImage('contain', 400, 100, 0, 0, 100, 100, { x: 0.5, y: 0 }), [0, 0, 400, 100, 0, 0, 100, 25])
  assert.deepEqual(fitImage('contain', 400, 100, 0, 0, 100, 100, { x: 0.5, y: 1 }), [0, 0, 400, 100, 0, 75, 100, 25])
})

// A stand-in 2D context that records what was drawn; text is 0.5em per character.
function recordingContext() {
  const calls = []
  let size = 10
  const ctx = new Proxy({ calls, letterSpacing: '0px' }, {
    get(target, prop) {
      if (prop in target) return target[prop]
      if (prop === 'measureText') return (text) => ({ width: Array.from(text).length * size * 0.5 })
      if (prop === 'createLinearGradient') return () => ({ addColorStop() {} })
      return (...args) => calls.push([prop, ...args])
    },
    set(target, prop, value) {
      target[prop] = value
      if (prop === 'font') size = Number(/(\d+(?:\.\d+)?)px/.exec(value)?.[1] ?? 10)
      if (prop === 'fillStyle' || prop === 'font') calls.push([prop, value])
      return true
    },
  })
  return { ctx, calls }
}

test('a filled template draws the feed picture inside the safe area and skips hidden layers', () => {
  const definition = template()
  definition.canvas.safe_area = { top: 40, right: 40, bottom: 40, left: 40 }
  const fill = feedValues(definition, item({ author: null }), {}, { locale: 'en-US', timeZone: 'UTC' })
  const picture = { source: { name: 'feed' }, width: 1600, height: 900 }
  const { ctx, calls } = recordingContext()

  const report = drawTemplate(ctx, {
    definition, values: fill.values, theme: themeFor(definition, null, false), images: new Map([[`feed:${ITEM}`, picture]]),
  })

  const draw = calls.find((c) => c[0] === 'drawImage')
  assert.equal(draw[1], picture.source)
  assert.deepEqual(draw.slice(6), [40, 40, 1000, 560], 'the picture fills the photo box inside the safe area')
  const texts = calls.filter((c) => c[0] === 'fillText').map((c) => c[1])
  assert.equal(texts.filter((t) => /Five|ways|launch/.test(t)).join(' '), 'Five ways to plan a launch')
  assert.ok(!texts.some((t) => t.startsWith('By ')), 'the byline is hidden')
  assert.deepEqual(report.truncated, [])
  for (const call of calls.filter((c) => c[0] === 'fillText')) {
    assert.ok(call[2] >= 40 && call[2] <= 1040, `text at x ${call[2]} is inside the safe area`)
  }
})

test('the editor outlines the safe area; the export does not', () => {
  const definition = { ...template(), canvas: { ...template().canvas, safe_area: { top: 10, right: 10, bottom: 10, left: 10 } } }
  const options = { definition, values: {}, theme: themeFor(definition, null, false), images: new Map() }
  const editor = recordingContext()
  drawTemplate(editor.ctx, { ...options, guides: true })
  assert.ok(editor.calls.some((c) => c[0] === 'strokeRect' && c[1] === 10 && c[3] === 1060))
  const exported = recordingContext()
  drawTemplate(exported.ctx, options)
  assert.ok(!exported.calls.some((c) => c[0] === 'strokeRect' && c[1] === 10 && c[3] === 1060))
})

test('palette fonts are untouched by feed filling', () => {
  assert.deepEqual(themeFor(template(), null, false).fonts, fonts)
})
