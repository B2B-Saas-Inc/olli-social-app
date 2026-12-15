// Run with: npm test. How Studio images are encoded for the Library.
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { encodeUnder, imageName, JPEG_QUALITIES, PUBLISH_MAX_BYTES } from './encode.ts'
import { MEDIA_RULES } from '../composer.ts'

// A fake encoder whose file shrinks as the quality drops.
function encoder(bytesAt) {
  const asked = []
  const encode = async (quality) => {
    asked.push(quality)
    return new Blob([new Uint8Array(bytesAt(quality))], { type: 'image/jpeg' })
  }
  return { encode, asked }
}

test('the size budget fits every network that takes images', () => {
  for (const [platform, rules] of Object.entries(MEDIA_RULES)) {
    if (rules.image.types.length === 0) continue
    assert.ok(rules.image.types.includes('image/jpeg'), `${platform} takes JPEG`)
    assert.ok(PUBLISH_MAX_BYTES <= rules.image.maxBytes, `${platform} takes ${PUBLISH_MAX_BYTES} bytes`)
  }
})

test('keeps the best quality when it already fits', async () => {
  const { encode, asked } = encoder(() => 400_000)
  const blob = await encodeUnder(encode)
  assert.equal(blob.size, 400_000)
  assert.deepEqual(asked, [JPEG_QUALITIES[0]])
})

test('lowers the quality until the file fits', async () => {
  const { encode, asked } = encoder((quality) => Math.round(quality * 1_200_000))
  const blob = await encodeUnder(encode)
  assert.ok(blob.size <= PUBLISH_MAX_BYTES)
  assert.deepEqual(asked, [0.92, 0.86, 0.8, 0.74])
  assert.equal(blob.size, Math.round(0.74 * 1_200_000))
})

test('returns the smallest when nothing fits', async () => {
  const { encode, asked } = encoder((quality) => Math.round(quality * 3_000_000))
  const blob = await encodeUnder(encode)
  assert.deepEqual(asked, [...JPEG_QUALITIES])
  assert.equal(blob.size, Math.round(0.62 * 3_000_000))
})

test('takes its own limit and qualities', async () => {
  const { encode, asked } = encoder((quality) => quality * 100)
  const blob = await encodeUnder(encode, 60, [0.9, 0.5])
  assert.equal(blob.size, 50)
  assert.deepEqual(asked, [0.9, 0.5])
})

test('names files by type', () => {
  assert.equal(imageName('Spring sale', 'image/jpeg'), 'spring-sale.jpg')
  assert.equal(imageName('Spring sale', 'image/png'), 'spring-sale.png')
  assert.equal(imageName('Spring sale'), 'spring-sale.png')
  assert.equal(imageName('!!!', 'image/jpeg'), 'studio.jpg')
})
