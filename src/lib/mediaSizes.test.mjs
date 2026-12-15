// Run with: npm test
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { aspectLabel, bestFit, sizeLabel } from './mediaSizes.ts'

test('common shapes get their usual names', () => {
  assert.equal(aspectLabel(1920, 1080), '16:9')
  assert.equal(aspectLabel(1080, 1920), '9:16')
  assert.equal(aspectLabel(1080, 1350), '4:5')
  assert.equal(aspectLabel(1200, 628), '1.91:1')
  assert.equal(aspectLabel(1000, 300), '3.33:1')
  assert.equal(aspectLabel(undefined, 1080), '')
  assert.equal(sizeLabel({ id: 'a', width: 1080, height: 1080 }), '1:1 · 1080×1080')
  assert.equal(sizeLabel({ id: 'a', name: 'clip.mp4' }), 'clip.mp4')
})

test('best fit picks the nearest shape, the larger on a tie, and matches the server', () => {
  // Same cases as spec/services/assets/size_choice_spec.rb.
  const smallSquare = { id: 'ss', width: 720, height: 720 }
  const bigSquare = { id: 'bs', width: 1080, height: 1080 }
  const wide = { id: 'w', width: 1920, height: 1080 }
  const portrait = { id: 'p', width: 1080, height: 1350 }
  const group = [wide, smallSquare, bigSquare, portrait]
  assert.equal(bestFit('linkedin', group), bigSquare)
  assert.equal(bestFit('instagram', group), portrait)
  assert.equal(bestFit('youtube', group), wide)
  assert.equal(bestFit('bluesky', group), undefined)
  assert.equal(bestFit('linkedin', [{ id: 'u' }]), undefined)
})

test('images are fitted to feed shapes: 4:5 on Instagram, never the 9:16 it refuses', () => {
  // Same cases as spec/services/assets/size_choice_spec.rb.
  const image = (id, width, height) => ({ id, type: 'image/png', width, height })
  const square = image('s', 1080, 1080)
  const portrait = image('p', 1080, 1350)
  const story = image('st', 1080, 1920)
  const wide = image('w', 1920, 1080)
  const group = [square, portrait, story, wide]
  assert.equal(bestFit('instagram', group), portrait)
  assert.equal(bestFit('facebook', group), portrait)
  assert.equal(bestFit('linkedin', group), square)
  assert.equal(bestFit('twitter', group), wide)
  assert.equal(bestFit('youtube', group), undefined)
})
