import { test } from 'node:test'
import assert from 'node:assert/strict'
import {
  faceLabel, familyStack, fontFileProblem, googleStylesheetUrl, groupUploads, guessFace, pickerOptions, searchFonts, sourceFor,
} from './brandFonts.ts'

// A slice of the catalog, most popular first as the API sends it.
const catalog = [
  { family: 'Roboto', category: 'sans-serif', weights: [100, 300, 400, 500, 700, 900], italic: true },
  { family: 'Open Sans', category: 'sans-serif', weights: [300, 400, 500, 600, 700, 800], italic: true },
  { family: 'Roboto Slab', category: 'serif', weights: [100, 200, 300, 400, 500, 600, 700, 800, 900], italic: false },
  { family: 'Lora', category: 'serif', weights: [400, 500, 600, 700], italic: true },
  { family: 'Noto Sans', category: 'sans-serif', weights: [400, 700], italic: true },
  { family: 'Bebas Neue', category: 'display', weights: [400], italic: false },
  { family: 'Acme', category: 'sans-serif', weights: [400], italic: false },
]

const upload = (family, weight = 400, style = 'normal', extra = {}) => ({
  id: `${family}-${weight}-${style}`, family, weight, style, category: 'serif', format: 'woff2', size_bytes: 1000,
  file_path: `/workspaces/w/brand_kit/fonts/${family}-${weight}-${style}/file`, created_at: '2026-12-14T00:00:00Z', ...extra,
})

test('searching puts the exact name first, then names that start with it, then word matches', () => {
  assert.deepEqual(searchFonts(catalog, 'roboto').map((f) => f.family), ['Roboto', 'Roboto Slab'])
  assert.deepEqual(searchFonts(catalog, 'sans').map((f) => f.family), ['Open Sans', 'Noto Sans'])
  assert.deepEqual(searchFonts(catalog, 'Lora').map((f) => f.family), ['Lora'])
})

test('searching ignores case, spacing and punctuation', () => {
  assert.equal(searchFonts(catalog, 'OPENSANS')[0].family, 'Open Sans')
  assert.equal(searchFonts(catalog, '  bebas-neue ')[0].family, 'Bebas Neue')
  assert.equal(searchFonts(catalog, 'ebas')[0].family, 'Bebas Neue')
})

test('an empty search lists the most popular, and a limit caps the list', () => {
  assert.deepEqual(searchFonts(catalog, '', 3).map((f) => f.family), ['Roboto', 'Open Sans', 'Roboto Slab'])
  assert.equal(searchFonts(catalog, 'zzz').length, 0)
})

test('the picker lists uploads first and hides a Google family an upload shares a name with', () => {
  const uploads = [upload('Acme'), upload('Acme', 700), upload('Brand Serif')]
  const options = pickerOptions('', uploads, catalog)
  assert.deepEqual(options.slice(0, 2), [
    { family: 'Acme', source: 'upload', category: 'serif' },
    { family: 'Brand Serif', source: 'upload', category: 'serif' },
  ])
  assert.ok(!options.some((o) => o.source === 'google' && o.family === 'Acme'))
  assert.equal(options[2].family, 'Roboto')
})

test('the picker narrows uploads and Google families with one search', () => {
  const options = pickerOptions('ro', [upload('Rosa Display')], catalog)
  assert.deepEqual(options.map((o) => `${o.source}:${o.family}`), ['upload:Rosa Display', 'google:Roboto', 'google:Roboto Slab'])
})

test('uploads group by family without regard to case, uprights before italics', () => {
  const groups = groupUploads([upload('acme', 700), upload('Acme', 400, 'italic'), upload('Acme'), upload('Zed')])
  assert.deepEqual(groups.map((g) => g.family), ['acme', 'Zed'])
  assert.deepEqual(groups[0].faces.map((f) => `${f.weight}${f.style[0]}`), ['400n', '700n', '400i'])
})

test('a stylesheet asks Google only for the faces a family has', () => {
  assert.equal(
    googleStylesheetUrl(catalog[3]),
    'https://fonts.googleapis.com/css2?family=Lora:ital,wght@0,400;0,500;0,600;0,700;1,400;1,700&display=swap',
  )
  assert.equal(
    googleStylesheetUrl({ family: 'Bebas Neue', weights: [400], italic: false }),
    'https://fonts.googleapis.com/css2?family=Bebas+Neue:ital,wght@0,400&display=swap',
  )
})

test('a file name fills in the family, weight and style', () => {
  assert.deepEqual(guessFace('AcmeSans-SemiBoldItalic.woff2'), { family: 'Acme Sans', weight: 600, style: 'italic' })
  assert.deepEqual(guessFace('acme_sans_bold.ttf'), { family: 'acme sans', weight: 700, style: 'normal' })
  assert.deepEqual(guessFace('ArchivoBlack-Regular.ttf'), { family: 'Archivo Black', weight: 400, style: 'normal' })
  assert.deepEqual(guessFace('Brand Serif Extra Light.otf'), { family: 'Brand Serif', weight: 200, style: 'normal' })
  assert.deepEqual(guessFace('Inter[wght].woff2'), { family: 'Inter', weight: 400, style: 'normal' })
  assert.deepEqual(guessFace('Italic.woff'), { family: 'Italic', weight: 400, style: 'normal' })
})

test('a file that is not a font, too large or empty is refused before upload', () => {
  assert.equal(fontFileProblem({ name: 'brand.woff2', size: 20_000 }), null)
  assert.equal(fontFileProblem({ name: 'BRAND.OTF', size: 20_000 }), null)
  assert.match(fontFileProblem({ name: 'logo.png', size: 20_000 }), /WOFF2, WOFF, TTF or OTF/)
  assert.match(fontFileProblem({ name: 'big.ttf', size: 6 * 1024 * 1024 }), /5 MB/)
  assert.match(fontFileProblem({ name: 'empty.woff', size: 0 }), /empty/)
})

test('a family resolves to an upload before the Google catalog, as the server does', () => {
  assert.deepEqual(sourceFor('acme', [upload('Acme')], catalog), { family: 'Acme', source: 'upload', category: 'serif' })
  assert.deepEqual(sourceFor('lora', [], catalog), {
    family: 'Lora', source: 'google', category: 'serif', weights: [400, 500, 600, 700], italic: true,
  })
  assert.equal(sourceFor('Papyrus', [], catalog), null)
  assert.equal(sourceFor('Lora', [], undefined), null)
})

test('a font stack puts the font first, then system fonts of its kind', () => {
  assert.match(familyStack('Lora', 'serif'), /^"Lora",Georgia/)
  assert.match(familyStack('Fira Code', 'monospace'), /^"Fira Code",ui-monospace/)
  assert.match(familyStack('Acme', 'display'), /^"Acme",system-ui/)
  assert.match(familyStack('Evil"; } body { x', 'serif'), /^"Evil body x",Georgia/)
  assert.match(familyStack(undefined), /^system-ui/)
})

test('faces are named the way people say them', () => {
  assert.equal(faceLabel({ weight: 400, style: 'normal' }), 'Regular')
  assert.equal(faceLabel({ weight: 400, style: 'italic' }), 'Italic')
  assert.equal(faceLabel({ weight: 700, style: 'italic' }), 'Bold italic')
})
