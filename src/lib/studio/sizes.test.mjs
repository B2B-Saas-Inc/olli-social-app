// Run with: npm test. A template in the four common post shapes.
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { adaptLayout, allLayers, mainKey, resetSize, shapeOf, sizesOf, STACK_SIZES, viewOf, withAllSizes, writeView } from './sizes.ts'
import { moveLayer, removeLayer, setLayerEditable } from './edit.ts'

const textStyle = { font: 'heading', size: 80, min_size: 40, weight: 700, italic: false, color: 'palette.text', align: 'left', vertical_align: 'top', line_height: 1.1, letter_spacing: 2, transform: 'none', max_lines: 3 }

const square = () => ({
  schema_version: 1,
  canvas: { width: 1080, height: 1080, background: { type: 'solid', color: '#FFFFFF' } },
  palette: { primary: '#2563EB', secondary: '#0F172A', accent: '#F59E0B', text: '#111111', background: '#FFFFFF' },
  fonts: { heading: 'Inter', body: 'Inter' },
  caption: { text: 'Read more', field: 'caption' },
  layers: [
    { id: 'bg', type: 'shape', shape: 'rect', x: 0, y: 0, width: 1080, height: 1080, rotation: 0, opacity: 1, fill: '#FFEEDD', radius: 0 },
    { id: 'photo', type: 'image', x: 0, y: 0, width: 1080, height: 540, rotation: 0, opacity: 1, field: 'photo', fit: 'cover', radius: 0 },
    { id: 'headline', type: 'text', x: 60, y: 600, width: 960, height: 300, rotation: 0, opacity: 1, field: 'headline', text: 'Headline', style: textStyle },
    { id: 'logo', type: 'image', x: 900, y: 960, width: 120, height: 60, rotation: 0, opacity: 1, fit: 'contain', radius: 8, brand: 'logo' },
  ],
  fields: [
    { key: 'photo', label: 'Photo', kind: 'image' },
    { key: 'headline', label: 'Headline', kind: 'text', max_chars: 60 },
    { key: 'caption', label: 'Post text', kind: 'long_text', max_chars: 2000 },
  ],
})

const byId = (layers, id) => layers.find((l) => l.id === id)

test('the shape of a canvas is found within 2%', () => {
  assert.equal(shapeOf(1080, 1080).key, '1:1')
  assert.equal(shapeOf(1600, 900).key, '16:9')
  assert.equal(shapeOf(1080, 1350).key, '4:5')
  assert.equal(shapeOf(1200, 628), null)
})

test('a template comes in four sizes, the main one first', () => {
  const views = sizesOf(square())
  assert.deepEqual(views.map((v) => v.key), ['1:1', '4:5', '9:16', '16:9'])
  assert.deepEqual(views.map((v) => [v.definition.canvas.width, v.definition.canvas.height]), [[1080, 1080], [1080, 1350], [1080, 1920], [1920, 1080]])
  assert.equal(views[0].main, true)
  assert.deepEqual(views.map((v) => v.stored), [true, false, false, false])
  assert.ok(views.every((v) => v.definition.sizes === undefined))
})

test('a main design of another shape is kept, with all four standard sizes after it', () => {
  const definition = { ...square(), canvas: { ...square().canvas, width: 1200, height: 628 } }
  assert.equal(mainKey(definition), 'main')
  const views = sizesOf(definition)
  assert.deepEqual(views.map((v) => v.key), ['main', ...STACK_SIZES.map((s) => s.key)])
  assert.match(views[0].label, /1200 × 628/)
})

test('adapting stretches full-canvas layers and keeps others in proportion and in place', () => {
  const { canvas, layers } = adaptLayout(square(), { width: 1920, height: 1080 })
  assert.deepEqual([canvas.width, canvas.height], [1920, 1080])
  // The background spans the canvas, so it stretches.
  assert.deepEqual(pick(byId(layers, 'bg')), { x: 0, y: 0, width: 1920, height: 1080 })
  // The photo spans the width only: it stretches across and keeps its height.
  assert.deepEqual(pick(byId(layers, 'photo')), { x: 0, y: 0, width: 1920, height: 540 })
  // The logo sat 60 px from the bottom-right corner and stays 60 px from it, at the same size.
  assert.deepEqual(pick(byId(layers, 'logo')), { x: 1740, y: 960, width: 120, height: 60 })
  // Text is not distorted: the same size on a canvas as tall as the original.
  assert.equal(byId(layers, 'headline').style.size, 80)
})

test('adapting to a smaller shape scales text, spacing and corners together', () => {
  const story = { ...square(), canvas: { ...square().canvas, width: 1080, height: 1920 } }
  const { layers } = adaptLayout(story, { width: 1920, height: 1080 })
  const headline = byId(layers, 'headline')
  assert.equal(headline.style.size, 45)
  assert.equal(headline.style.min_size, 22.5)
  assert.equal(headline.style.letter_spacing, 1.1)
  assert.equal(byId(layers, 'logo').radius, 5)
})

test('the Story size keeps clear of the Stories and Reels controls', () => {
  const { canvas, layers } = adaptLayout(square(), { width: 1080, height: 1920 })
  assert.deepEqual(canvas.safe_area, { top: 269, right: 0, bottom: 384, left: 0 })
  const headline = byId(layers, 'headline')
  assert.ok(headline.y >= 269 && headline.y + headline.height <= 1920 - 384, JSON.stringify(pick(headline)))
})

test('every layer stays on the canvas it was on', () => {
  for (const shape of STACK_SIZES) {
    const { layers } = adaptLayout(square(), shape)
    for (const layer of layers) {
      assert.ok(layer.x >= 0 && layer.x + layer.width <= shape.width + 1, `${shape.key} ${layer.id} x`)
      assert.ok(layer.y >= 0 && layer.y + layer.height <= shape.height + 1, `${shape.key} ${layer.id} y`)
    }
  }
})

test('editing one size leaves the others as they were', () => {
  const definition = square()
  const story = moveLayer(viewOf(definition, '9:16'), 'headline', 0, 200)
  const next = writeView(definition, '9:16', story)

  assert.deepEqual(next.sizes.map((s) => s.key), ['9:16'])
  assert.equal(byId(viewOf(next, '9:16').layers, 'headline').y, byId(viewOf(definition, '9:16').layers, 'headline').y + 200)
  assert.deepEqual(viewOf(next, '1:1').layers, definition.layers)
  assert.deepEqual(viewOf(next, '4:5').layers, viewOf(definition, '4:5').layers)
})

test('saving stores every size, and the main design no longer moves them', () => {
  const saved = withAllSizes(square())
  assert.deepEqual(saved.sizes.map((s) => s.key), ['4:5', '9:16', '16:9'])
  const before = viewOf(saved, '16:9').layers

  const moved = writeView(saved, '1:1', moveLayer(viewOf(saved, '1:1'), 'headline', 0, 100))
  assert.equal(byId(viewOf(moved, '1:1').layers, 'headline').y, 700)
  assert.deepEqual(viewOf(moved, '16:9').layers, before)
})

test('a size can be laid out again from the main design', () => {
  const edited = writeView(square(), '4:5', moveLayer(viewOf(square(), '4:5'), 'logo', -500, 0))
  const reset = resetSize(edited, '4:5')
  assert.deepEqual(viewOf(reset, '4:5').layers, viewOf(square(), '4:5').layers)
  assert.deepEqual(reset.sizes, [])
})

test('palette, fonts and the post text are shared by every size', () => {
  const view = { ...viewOf(withAllSizes(square()), '16:9'), palette: { ...square().palette, primary: '#FF0000' }, caption: { text: 'New', field: 'caption' } }
  const next = writeView(withAllSizes(square()), '16:9', view)
  assert.equal(next.palette.primary, '#FF0000')
  assert.equal(viewOf(next, '1:1').caption.text, 'New')
})

test('a field stays while any size shows it, and goes with the last layer showing it', () => {
  const saved = withAllSizes(square())
  const withoutHeadline = writeView(saved, '1:1', removeLayer(viewOf(saved, '1:1'), 'headline'))
  assert.ok(withoutHeadline.fields.some((f) => f.key === 'headline'), 'the other sizes still show it')

  let gone = withoutHeadline
  for (const key of ['4:5', '9:16', '16:9']) gone = writeView(gone, key, removeLayer(viewOf(gone, key), 'headline'))
  assert.ok(!gone.fields.some((f) => f.key === 'headline'))
  assert.ok(gone.fields.some((f) => f.key === 'caption'), 'the post text has no layer and stays')
})

test('a field added in one size is filled in for every size', () => {
  const saved = withAllSizes(square())
  const story = viewOf(saved, '9:16')
  const withKicker = { ...story, layers: [...story.layers, { id: 'kicker', name: 'Kicker', type: 'text', x: 60, y: 300, width: 960, height: 80, rotation: 0, opacity: 1, text: 'NEW', style: textStyle }] }
  const next = writeView(saved, '9:16', setLayerEditable(withKicker, 'kicker', true))
  assert.ok(next.fields.some((f) => f.key === 'kicker'))
  assert.ok(allLayers(next).some((l) => l.field === 'kicker'))
  assert.ok(!viewOf(next, '1:1').layers.some((l) => l.id === 'kicker'))
})

function pick(layer) {
  return { x: layer.x, y: layer.y, width: layer.width, height: layer.height }
}
