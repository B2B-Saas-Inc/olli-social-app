// Run with: npm test
import { test } from 'node:test'
import assert from 'node:assert/strict'
import {
  addLayer, duplicateLayer, reorderLayer, resizeBox, resizeLayer, setCanvas, snap, MAX_LAYERS,
} from './edit.ts'
import { canRedo, canUndo, createHistory, isDirty, push, redo, seal, undo } from './history.ts'

const ID = /^[a-z0-9][a-z0-9_-]{0,39}$/
const palette = { primary: '#2563EB', secondary: '#0F172A', accent: '#F59E0B', text: '#111111', background: '#FFFFFF' }
const blank = () => ({
  schema_version: 1,
  canvas: { width: 1080, height: 1080, background: { type: 'solid', color: 'palette.background' } },
  palette, fonts: { heading: 'Inter', body: 'Inter' }, layers: [], fields: [],
})

test('addLayer adds centred layers with unique valid ids and numbered names', () => {
  let d = blank()
  const ids = []
  for (const kind of ['text', 'text', 'image', 'rect', 'ellipse', 'line']) {
    const r = addLayer(d, kind)
    assert.ok(r.id && ID.test(r.id))
    ids.push(r.id)
    d = r.definition
  }
  assert.equal(new Set(ids).size, 6)
  assert.deepEqual(d.layers.map((l) => l.name), ['Text', 'Text 2', 'Image', 'Box', 'Circle', 'Line'])
  const text = d.layers[0]
  assert.equal(text.style.size, 72)
  assert.equal(text.style.font, 'body')
  assert.equal(text.style.weight, 600)
  assert.equal(text.x + text.width / 2, 540)
  assert.equal(d.layers[2].fit, 'cover')
  assert.equal(d.layers[3].fill, 'palette.primary')
})

test('a second new layer of the same size steps clear of the first', () => {
  let d = addLayer(blank(), 'rect').definition
  d = addLayer(d, 'ellipse').definition
  const [box, circle] = d.layers
  assert.deepEqual([box.x, box.y], [324, 324])
  assert.deepEqual([circle.x, circle.y], [364, 364])
})

test('addLayer refuses at the layer limit', () => {
  let d = blank()
  for (let i = 0; i < MAX_LAYERS; i++) d = addLayer(d, 'rect').definition
  assert.equal(d.layers.length, MAX_LAYERS)
  const r = addLayer(d, 'text')
  assert.equal(r.definition, d)
  assert.equal(r.id, null)
})

test('duplicateLayer offsets the copy and drops the field', () => {
  let d = addLayer(blank(), 'text').definition
  d = { ...d, layers: [{ ...d.layers[0], field: 'headline' }], fields: [{ key: 'headline', label: 'H', kind: 'text' }] }
  const r = duplicateLayer(d, d.layers[0].id)
  assert.equal(r.definition.layers.length, 2)
  const copy = r.definition.layers[1]
  assert.equal(copy.id, r.id)
  assert.notEqual(copy.id, d.layers[0].id)
  assert.ok(ID.test(copy.id))
  assert.equal(copy.name, 'Text copy')
  assert.equal(copy.x, d.layers[0].x + 24)
  assert.equal('field' in copy, false)
})

test('resizeBox keeps the opposite edge and a minimum size', () => {
  const box = { x: 100, y: 100, width: 200, height: 100 }
  assert.deepEqual(resizeBox(box, 'e', 50, 0), { x: 100, y: 100, width: 250, height: 100 })
  assert.deepEqual(resizeBox(box, 'w', 50, 0), { x: 150, y: 100, width: 150, height: 100 })
  assert.deepEqual(resizeBox(box, 'nw', -20, -10), { x: 80, y: 90, width: 220, height: 110 })
  assert.deepEqual(resizeBox(box, 'w', 500, 0), { x: 292, y: 100, width: 8, height: 100 })
  assert.deepEqual(resizeBox(box, 's', 0, -500), { x: 100, y: 100, width: 200, height: 8 })
})

test('resizeBox with the aspect locked keeps the shape', () => {
  const box = { x: 0, y: 0, width: 200, height: 100 }
  assert.deepEqual(resizeBox(box, 'se', 100, 0, { lockAspect: true }), { x: 0, y: 0, width: 300, height: 150 })
  assert.deepEqual(resizeBox(box, 'nw', -100, 0, { lockAspect: true }), { x: -100, y: -50, width: 300, height: 150 })
  const edge = resizeBox(box, 'e', 100, 0, { lockAspect: true })
  assert.equal(edge.width / edge.height, 2)
})

test('resizeLayer changes the layer in whole pixels', () => {
  const d = addLayer(blank(), 'rect').definition
  const layer = d.layers[0]
  const next = resizeLayer(d, layer.id, 'e', 10.4, 0)
  assert.equal(next.layers[0].width, layer.width + 10)
  assert.equal(resizeLayer(d, 'nope', 'e', 10, 0), d)
})

test('reorderLayer moves a layer to an index', () => {
  let d = blank()
  for (const k of ['rect', 'ellipse', 'line']) d = addLayer(d, k).definition
  const [a, b, c] = d.layers.map((l) => l.id)
  assert.deepEqual(reorderLayer(d, c, 0).layers.map((l) => l.id), [c, a, b])
  assert.deepEqual(reorderLayer(d, a, 99).layers.map((l) => l.id), [b, c, a])
  assert.equal(reorderLayer(d, b, 1), d)
})

test('setCanvas clamps the size and cleans a gradient', () => {
  const d = blank()
  assert.equal(setCanvas(d, { width: 50 }).canvas.width, 200)
  assert.equal(setCanvas(d, { height: 9000 }).canvas.height, 4000)
  const g = setCanvas(d, { background: { type: 'gradient', colors: ['#111111', '#222222', '#333333', '#444444'], angle: 400 } })
  assert.equal(g.canvas.background.colors.length, 3)
  assert.equal(g.canvas.background.angle, 360)
  const solid = setCanvas(d, { background: { type: 'gradient', colors: ['#111111'], angle: 0 } })
  assert.equal(solid.canvas.background.type, 'solid')
})

test('snap pulls a moved box to the canvas centre and edges, and reports guides', () => {
  const canvas = { width: 1000, height: 1000 }
  const centred = snap({ x: 395, y: 300, width: 200, height: 100 }, canvas, 'move')
  assert.equal(centred.box.x, 400)
  assert.deepEqual(centred.guides, [{ axis: 'x', position: 500 }])
  const edge = snap({ x: 5, y: 3, width: 100, height: 100 }, canvas, 'move')
  assert.deepEqual([edge.box.x, edge.box.y], [0, 0])
  assert.equal(edge.guides.length, 2)
  const far = snap({ x: 100, y: 200, width: 100, height: 100 }, canvas, 'move')
  assert.deepEqual(far.guides, [])
})

test('snap on resize moves only the edge being dragged, and uses the safe area', () => {
  const canvas = { width: 1000, height: 1000, safe_area: { top: 60, right: 60, bottom: 60, left: 60 } }
  const r = snap({ x: 100, y: 100, width: 845, height: 100 }, canvas, 'e')
  assert.equal(r.box.x + r.box.width, 940)
  assert.equal(r.box.x, 100)
  const w = snap({ x: 64, y: 100, width: 100, height: 100 }, canvas, 'w')
  assert.equal(w.box.x, 60)
  assert.equal(w.box.x + w.box.width, 164)
})

test('history undoes, redoes and joins quick edits of one kind', () => {
  let h = createHistory('a')
  h = push(h, 'b', { now: 0 })
  h = push(h, 'c', { now: 1 })
  assert.equal(h.past.length, 2)
  h = push(h, 'd', { key: 'nudge', now: 10 })
  h = push(h, 'e', { key: 'nudge', now: 200 })
  assert.equal(h.past.length, 3)
  h = push(h, 'f', { key: 'nudge', now: 5000 })
  assert.equal(h.past.length, 4)
  h = undo(h)
  assert.equal(h.present, 'e')
  assert.ok(canRedo(h))
  h = redo(h)
  assert.equal(h.present, 'f')
  assert.equal(isDirty(h), true)
})

test('history holds a drag as one step until sealed, and caps at 50', () => {
  let h = createHistory(0)
  for (let i = 1; i <= 20; i++) h = push(h, i, { key: 'drag', hold: true, now: i * 5000 })
  assert.equal(h.past.length, 1)
  h = seal(h)
  h = push(h, 21, { key: 'drag', hold: true, now: 999999 })
  assert.equal(h.past.length, 2)
  let long = createHistory(0)
  for (let i = 1; i <= 80; i++) long = push(long, i)
  assert.equal(long.past.length, 50)
  assert.equal(canUndo(createHistory(1)), false)
  assert.equal(isDirty(undo(push(createHistory(1), 2))), false)
})
