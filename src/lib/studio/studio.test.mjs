// Run with: npm test (Node 22.18 or later, which loads the .ts import directly)
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { layoutText, wrap } from './textLayout.ts'
import { applyTransform, cleanPalette, cssFont, fontsUsed, resolveColor, resolveFont, themeFor } from './style.ts'
import { captionFor, imageFor, imagesNeeded, initialValues, normalizeValues, overLimit, textFor } from './fill.ts'
import { drawTemplate, fitImage, gradientLine } from './draw.ts'
import { fontPlan, fontStylesheetUrl } from './fonts.ts'

// Every character is 10px wide at size 10, scaling with the size.
const mono = (text, size) => Array.from(text).length * size
const style = (overrides = {}) => ({ size: 10, min_size: 10, line_height: 1, letter_spacing: 0, max_lines: 0, ...overrides })

const palette = { primary: '#2563EB', secondary: '#0F172A', accent: '#F59E0B', text: '#111111', background: '#FFFFFF' }
const fonts = { heading: 'Playfair Display', body: 'Inter' }
const ASSET = '11111111-2222-3333-4444-555555555555'
const LOGO = '99999999-2222-3333-4444-555555555555'

const definition = () => ({
  schema_version: 1,
  canvas: { width: 1080, height: 1080, background: { type: 'solid', color: 'palette.background' } },
  palette,
  fonts,
  caption: { text: 'Join us on Friday', field: 'caption' },
  layers: [
    { id: 'bar', type: 'shape', shape: 'rect', x: 0, y: 0, width: 1080, height: 100, rotation: 0, opacity: 1, radius: 0, fill: 'palette.primary' },
    { id: 'title', type: 'text', x: 80, y: 200, width: 920, height: 300, rotation: 0, opacity: 1, field: 'headline', text: 'Big launch',
      style: { font: 'heading', size: 96, min_size: 48, weight: 700, italic: false, color: 'palette.text', align: 'center', vertical_align: 'middle', line_height: 1.1, letter_spacing: 0, transform: 'uppercase', max_lines: 3 } },
    { id: 'photo', type: 'image', x: 80, y: 600, width: 400, height: 400, rotation: 0, opacity: 1, field: 'photo', fit: 'cover', radius: 24, asset_id: ASSET },
    { id: 'logo', type: 'image', x: 900, y: 940, width: 120, height: 80, rotation: 0, opacity: 1, fit: 'contain', radius: 0, brand: 'logo' },
  ],
  fields: [
    { key: 'headline', label: 'Headline', kind: 'text', max_chars: 40 },
    { key: 'photo', label: 'Photo', kind: 'image' },
    { key: 'caption', label: 'Post text', kind: 'long_text', max_chars: 2000 },
  ],
})

test('wrap keeps words whole and splits only a word wider than the box', () => {
  const widthOf = (t) => mono(t, 10)
  assert.deepEqual(wrap(['one two three'], 70, widthOf), ['one two', 'three'])
  assert.deepEqual(wrap(['abcdefghij'], 40, widthOf), ['abcd', 'efgh', 'ij'])
  assert.deepEqual(wrap(['first', '', 'third'], 100, widthOf), ['first', '', 'third'])
})

test('text that fits stays at its design size', () => {
  const layout = layoutText({ text: 'Hello world', style: style({ size: 10, min_size: 5 }), width: 200, height: 20, measure: mono })
  assert.equal(layout.size, 10)
  assert.deepEqual(layout.lines, ['Hello world'])
  assert.equal(layout.truncated, false)
})

test('long text shrinks toward min_size before anything is cut', () => {
  const layout = layoutText({ text: 'a much longer headline here', style: style({ size: 20, min_size: 8 }), width: 200, height: 40, measure: mono })
  assert.ok(layout.size < 20 && layout.size >= 8, `size ${layout.size}`)
  assert.equal(layout.truncated, false)
  assert.ok(layout.lines.length * layout.lineHeight <= 40.5)
})

test('max_lines counts as overflow even when the box is tall', () => {
  const layout = layoutText({ text: 'one two three four', style: style({ size: 10, min_size: 10, max_lines: 2 }), width: 80, height: 1000, measure: mono })
  assert.equal(layout.lines.length, 2)
  assert.equal(layout.truncated, true)
  assert.match(layout.lines[1], /…$/)
  assert.ok(mono(layout.lines[1], 10) <= 80)
})

test('text that cannot fit at min_size is cut to the lines the box holds', () => {
  const layout = layoutText({ text: 'aaaa bbbb cccc dddd eeee', style: style({ size: 10, min_size: 10 }), width: 50, height: 25, measure: mono })
  assert.equal(layout.lines.length, 2)
  assert.equal(layout.truncated, true)
})

test('letter spacing counts toward width and shrinks with the text', () => {
  const tight = layoutText({ text: 'abcde', style: style({ size: 10, min_size: 5, letter_spacing: 0 }), width: 50, height: 10, measure: mono })
  const spaced = layoutText({ text: 'abcde', style: style({ size: 10, min_size: 5, letter_spacing: 5 }), width: 50, height: 10, measure: mono })
  assert.equal(tight.size, 10)
  assert.ok(spaced.size < 10)
  assert.ok(spaced.letterSpacing < 5)
})

test('palette tokens and hex colours resolve; anything else is no colour', () => {
  assert.equal(resolveColor('palette.primary', palette), '#2563EB')
  assert.equal(resolveColor('#ABC', palette), '#ABC')
  assert.equal(resolveColor('red', palette), null)
  assert.equal(resolveColor(undefined, palette), null)
})

test('font references name a role or a Studio family', () => {
  assert.equal(resolveFont('heading', fonts), 'Playfair Display')
  assert.equal(resolveFont('body', fonts), 'Inter')
  assert.equal(resolveFont('Oswald', fonts), 'Oswald')
  assert.equal(resolveFont('Comic Sans MS', fonts), 'Inter')
  assert.deepEqual(fontsUsed(definition(), fonts), ['Playfair Display'])
  assert.equal(cssFont({ italic: true, weight: 700 }, 48.123, 'Inter'), 'italic 700 48.12px "Inter", sans-serif')
  assert.equal(applyTransform('Hello', 'uppercase'), 'HELLO')
})

test('the brand kit replaces palette, fonts and logo only when switched on and set up', () => {
  const kit = { palette: { ...palette, primary: '#FF0000' }, fonts: { heading: 'Oswald', body: 'Lato' }, logo_asset_id: LOGO, configured: true }
  assert.equal(themeFor(definition(), kit, true).palette.primary, '#FF0000')
  assert.equal(themeFor(definition(), kit, true).logoAssetId, LOGO)
  assert.equal(themeFor(definition(), kit, false).palette.primary, '#2563EB')
  assert.equal(themeFor(definition(), kit, false).logoAssetId, null)
  assert.equal(themeFor(definition(), { ...kit, configured: false }, true).fonts.heading, 'Playfair Display')
})

test('cleanPalette keeps valid hex values and falls back for the rest', () => {
  assert.deepEqual(cleanPalette({ primary: '#abcdef', accent: 'nope' }, palette), { ...palette, primary: '#ABCDEF' })
})

test('the form starts from the template\'s own words and pictures', () => {
  assert.deepEqual(initialValues(definition()), { headline: 'Big launch', photo: { asset_id: ASSET }, caption: 'Join us on Friday' })
})

test('values are limited to the template\'s fields and lengths', () => {
  const values = normalizeValues(definition(), {
    headline: 'x'.repeat(50), photo: { asset_id: 'not-a-uuid' }, caption: 'Hi', extra: 'dropped',
  })
  assert.deepEqual(values, { headline: 'x'.repeat(40), caption: 'Hi' })
  assert.deepEqual(overLimit(definition().fields, { headline: 'x'.repeat(41) }), ['headline'])
})

test('layers show the person\'s value, then the brand logo, then the template\'s own', () => {
  const def = definition()
  const [, title, photo, logo] = def.layers
  assert.equal(textFor(title, {}), 'Big launch')
  assert.equal(textFor(title, { headline: 'New' }), 'New')
  const other = '22222222-2222-3333-4444-555555555555'
  assert.equal(imageFor(photo, { photo: { asset_id: other } }, { logoAssetId: null }), other)
  assert.equal(imageFor(photo, {}, { logoAssetId: null }), ASSET)
  assert.equal(imageFor(logo, {}, { logoAssetId: LOGO }), LOGO)
  assert.equal(imageFor(logo, {}, { logoAssetId: null }), null)
  assert.deepEqual(imagesNeeded(def, {}, { logoAssetId: LOGO }), [ASSET, LOGO])
  assert.equal(captionFor(def, {}), 'Join us on Friday')
  assert.equal(captionFor(def, { caption: '' }), '')
})

test('cover crops the picture centred; contain fits it inside the box', () => {
  assert.deepEqual(fitImage('cover', 200, 100, 0, 0, 100, 100), [50, 0, 100, 100, 0, 0, 100, 100])
  assert.deepEqual(fitImage('contain', 200, 100, 0, 0, 100, 100), [0, 0, 200, 100, 0, 25, 100, 50])
})

test('gradient angles follow CSS: 180° runs top to bottom, 90° left to right', () => {
  assert.deepEqual(gradientLine(180, 100, 200).map((n) => Math.round(n) + 0), [50, 0, 50, 200])
  assert.deepEqual(gradientLine(90, 100, 200).map((n) => Math.round(n) + 0), [0, 100, 100, 100])
})

// A stand-in 2D context that records what was drawn.
function recordingContext() {
  const calls = []
  const ctx = new Proxy({ calls, letterSpacing: '0px' }, {
    get(target, prop) {
      if (prop in target) return target[prop]
      if (prop === 'measureText') return (text) => ({ width: Array.from(text).length * 20 })
      if (prop === 'createLinearGradient') return () => ({ addColorStop() {} })
      return (...args) => calls.push([prop, ...args])
    },
    set(target, prop, value) {
      target[prop] = value
      if (prop === 'fillStyle' || prop === 'font') calls.push([prop, value])
      return true
    },
  })
  return { ctx, calls }
}

test('drawing paints the background, shapes, images and text with the theme', () => {
  const { ctx, calls } = recordingContext()
  const image = { source: {}, width: 800, height: 400 }
  const report = drawTemplate(ctx, {
    definition: definition(),
    values: { headline: 'Hello' },
    theme: themeFor(definition(), null, false),
    images: new Map([[ASSET, image]]),
    placeholders: true,
  })
  assert.deepEqual(report.truncated, [])
  assert.deepEqual(calls.find((c) => c[0] === 'fillStyle'), ['fillStyle', '#FFFFFF'])
  assert.ok(calls.some((c) => c[0] === 'fillStyle' && c[1] === '#2563EB'), 'the bar uses palette.primary')
  assert.ok(calls.some((c) => c[0] === 'drawImage' && c[1] === image.source), 'the photo is drawn')
  assert.ok(calls.some((c) => c[0] === 'fillText' && c[1] === 'HELLO'), 'the headline is drawn uppercased')
  assert.ok(calls.some((c) => c[0] === 'fillText' && c[1] === 'Logo'), 'the empty logo slot shows a placeholder')
  assert.ok(calls.some((c) => c[0] === 'font' && /"Playfair Display"/.test(c[1])), 'the heading font is used')
})

test('the export leaves empty image slots blank and reports cut text', () => {
  const { ctx, calls } = recordingContext()
  const report = drawTemplate(ctx, {
    definition: definition(),
    values: { headline: 'word '.repeat(200) },
    theme: themeFor(definition(), null, false),
    images: new Map(),
  })
  assert.deepEqual(report.truncated, ['title'])
  assert.ok(!calls.some((c) => c[0] === 'fillText' && c[1] === 'Logo'))
})

test('font stylesheets are only made for Studio families', () => {
  assert.equal(fontStylesheetUrl('Playfair Display'), 'https://fonts.googleapis.com/css2?family=Playfair+Display:wght@400..900&display=swap')
  assert.equal(fontStylesheetUrl('Bebas Neue'), 'https://fonts.googleapis.com/css2?family=Bebas+Neue&display=swap')
  assert.equal(fontStylesheetUrl('Papyrus'), null)
})

test('clicking picks the topmost layer under the pointer', async () => {
  const { layerAt } = await import('./edit.ts')
  assert.equal(layerAt(definition(), 950, 960).id, 'logo')
  assert.equal(layerAt(definition(), 500, 50).id, 'bar')
  assert.equal(layerAt(definition(), 1070, 1075), null)
})

test('moving and restacking change one layer and leave the rest', async () => {
  const { moveLayer, restack } = await import('./edit.ts')
  const def = definition()
  const moved = moveLayer(def, 'title', 10.4, -5.6)
  assert.deepEqual([moved.layers[1].x, moved.layers[1].y], [90, 194])
  assert.equal(moved.layers[0], def.layers[0])
  assert.deepEqual(restack(def, 'bar', 1).layers.map((l) => l.id), ['title', 'bar', 'photo', 'logo'])
  assert.equal(restack(def, 'logo', 1), def)
})

test('a layer can become a field to fill in and go back to fixed design', async () => {
  const { setLayerEditable, removeLayer } = await import('./edit.ts')
  const fixed = setLayerEditable(definition(), 'title', false)
  assert.equal(fixed.layers[1].field, undefined)
  assert.deepEqual(fixed.fields.map((f) => f.key), ['photo', 'caption'])

  const logo = setLayerEditable(definition(), 'logo', true)
  assert.equal(logo.layers[3].field, 'logo')
  assert.deepEqual(logo.fields.at(-1), { key: 'logo', label: 'Image', kind: 'image' })

  assert.deepEqual(removeLayer(definition(), 'photo').fields.map((f) => f.key), ['headline', 'caption'])
})

test('the source crop turns the creative box into image pixels', async () => {
  const { sourceCrop } = await import('./edit.ts')
  assert.deepEqual(sourceCrop([0.1, 0.2, 0.9, 0.7], 1000, 2000).map(Math.round), [100, 400, 800, 1000])
  assert.deepEqual(sourceCrop(null, 10, 20), [0, 0, 10, 20])
})

test('a brand kit font loads from its upload or its Google stylesheet', () => {
  const upload = { id: 'f1', family: 'Acme Display', weight: 700, style: 'normal', category: 'display', format: 'woff2' }
  const brand = {
    sources: [
      { family: 'Acme Display', source: 'upload', category: 'display' },
      { family: 'Lora', source: 'google', category: 'serif', weights: [400, 700], italic: true },
    ],
    uploads: [upload, { ...upload, id: 'f2', family: 'Other' }],
  }
  assert.deepEqual(fontPlan('acme display', brand), { kind: 'upload', files: [upload] })
  assert.deepEqual(fontPlan('Lora', brand), {
    kind: 'stylesheet', href: 'https://fonts.googleapis.com/css2?family=Lora:ital,wght@0,400;0,700;1,400;1,700&display=swap',
  })
  assert.equal(fontPlan('Bebas Neue', brand).href, fontStylesheetUrl('Bebas Neue'))
  assert.equal(fontPlan('Papyrus', brand), null)
  assert.equal(fontPlan('Lora'), null)
})
