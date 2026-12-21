// Run with: npm test (Node 22.18 or later, which loads the .ts import directly)
import { test } from 'node:test'
import assert from 'node:assert/strict'
import {
  emptyComposer, fileIdsIn, filesOf, followOriginal, fromDraftFields, problemsFor, requirementsFor, resolvePost,
  setOriginalSize, setPlatformFiles, setPlatformMedia, setPlatformPosts, setPlatformSize, splitThread, toDraftFields, toSentVersions, withFiles,
} from './composer.ts'
import { postLength } from './social.ts'

const jpeg = { id: 'a1', name: 'photo.jpg', type: 'image/jpeg', bytes: 100_000, width: 1080, height: 1080 }
const video = { id: 'v1', name: 'clip.mp4', type: 'video/mp4', bytes: 5_000_000, width: 1280, height: 720, duration: 30 }
const written = (text) => ({ ...emptyComposer(), text })

test('Bluesky counts graphemes, including multi-code-point emoji', () => {
  const caption = '👩‍💻' + 'x'.repeat(299)
  assert.deepEqual(problemsFor('bluesky', [caption], jpeg), [])
  assert.match(problemsFor('bluesky', [caption + 'y'], jpeg).join(), /301/)
})

test('YouTube keeps a blank description, separate thumbnail and audience without changing other networks', () => {
  const state = { ...written('Shared copy'), versions: { youtube: { title: 'Video', text: '', replies: [], media: video, thumbnail: jpeg, visibility: 'private', made_for_kids: false } } }
  const draft = toDraftFields(state)
  assert.deepEqual(fileIdsIn(draft).sort(), [jpeg.id, video.id].sort())
  const restored = fromDraftFields(draft, new Map([[video.id, video], [jpeg.id, jpeg]]))
  assert.deepEqual(restored, state)
  const sent = toSentVersions(restored, ['youtube', 'bluesky'])
  assert.equal(sent.youtube.content, '')
  assert.equal(sent.youtube.thumbnail_asset_id, jpeg.id)
  assert.equal(sent.bluesky.content, 'Shared copy')
  assert.equal(sent.bluesky.thumbnail_asset_id, undefined)
})

test('Threads validates its own caption and rejects videos before scheduling', () => {
  assert.deepEqual(problemsFor('threads', ['x'.repeat(500)], jpeg), [])
  assert.match(problemsFor('threads', ['x'.repeat(501)], null).join(), /500/)
  assert.deepEqual(problemsFor('threads', ['A clip'], video), [])
  assert.deepEqual(problemsFor('bluesky', ['A clip'], video), [])
  const portrait = { ...video, width: 1080, height: 1920, duration: 32 }
  assert.deepEqual(problemsFor('threads', ['A clip'], portrait), [])
  assert.deepEqual(problemsFor('bluesky', ['A clip'], portrait), [])
  assert.deepEqual(problemsFor('bluesky', ['A clip'], { ...video, type: 'video/quicktime' }), ['Bluesky accepts MP4 videos only.'])
  assert.deepEqual(problemsFor('bluesky', ['A clip'], { ...video, bytes: 301 * 1024 * 1024 }), ['Bluesky videos must be under 300 MB.'])
  assert.deepEqual(problemsFor('threads', ['A clip'], { ...video, duration: 301 }), ['Threads videos run 0.1 s to 5 min; this one is 5 min 1 s.'])
  assert.deepEqual(problemsFor('threads', ['A clip'], { ...video, width: 2160 }), ['Threads videos can be 1920 pixels wide at most; this one is 2160.'])
})

test('an image description survives saving and goes with the image to every network that takes one', () => {
  const state = { ...written('Hello'), media: { ...jpeg, alt: 'Calendar on a desk' }, versions: {} }
  const restored = fromDraftFields(toDraftFields(state), new Map([[jpeg.id, jpeg]]))
  assert.deepEqual(restored, state)
  const sent = toSentVersions(restored, ['threads', 'facebook'])
  assert.deepEqual(sent.threads.media_items, [{ asset_id: jpeg.id, alt_text: 'Calendar on a desk' }])
  assert.deepEqual(sent.facebook.media_items, [{ asset_id: jpeg.id, alt_text: 'Calendar on a desk' }])
  assert.deepEqual(toSentVersions(setPlatformMedia(restored, 'threads', null), ['threads']).threads.media_items, [])
})

test('a description an older draft kept for one network stays with that network only', () => {
  const restored = fromDraftFields({ content: 'Hello', media_asset_id: jpeg.id, variants: { threads: { alt_text: 'Calendar on a desk' } } }, new Map([[jpeg.id, jpeg]]))
  assert.equal(restored.media.alt, undefined)
  assert.deepEqual(toSentVersions(restored, ['threads']).threads.media_items, [{ asset_id: jpeg.id, alt_text: 'Calendar on a desk' }])
  assert.deepEqual(toSentVersions(restored, ['facebook']).facebook.media_items, [{ asset_id: jpeg.id }])
})

test('every network follows the original until it is edited', () => {
  let state = written('Hello')
  assert.deepEqual(resolvePost(state, 'linkedin').posts, ['Hello'])
  assert.deepEqual(resolvePost(state, 'facebook').posts, ['Hello'])
  state = { ...state, text: 'Hello again' }
  assert.deepEqual(resolvePost(state, 'linkedin').posts, ['Hello again'])
})

test('editing one network leaves the original and the others alone, both ways', () => {
  let state = setPlatformPosts(written('Original'), 'facebook', ['For Facebook'])
  assert.equal(state.text, 'Original')
  assert.deepEqual(resolvePost(state, 'linkedin').posts, ['Original'])
  state = { ...state, text: 'Original, revised' }
  assert.deepEqual(resolvePost(state, 'facebook').posts, ['For Facebook'])
  assert.deepEqual(resolvePost(state, 'linkedin').posts, ['Original, revised'])
  assert.deepEqual(resolvePost(followOriginal(state, 'facebook'), 'facebook').posts, ['Original, revised'])
})

test('text and attachment are customized separately', () => {
  let state = setPlatformMedia({ ...written('Hi'), media: video }, 'instagram', jpeg)
  state = { ...state, text: 'Hi there' }
  assert.deepEqual(resolvePost(state, 'instagram').posts, ['Hi there'])
  assert.equal(resolvePost(state, 'instagram').media.id, 'a1')
  assert.equal(resolvePost(state, 'linkedin').media.id, 'v1')
  assert.equal(resolvePost(setPlatformMedia(state, 'linkedin', null), 'linkedin').media, null)
})

test('long text becomes an X thread that keeps every word and fits each post', () => {
  const sentence = 'This sentence is long enough to need company on the same network. '
  const text = sentence.repeat(12).trim()
  const posts = splitThread(text)
  assert.ok(posts.length > 2)
  assert.ok(posts.every((post) => postLength('twitter', post) <= 280))
  assert.ok(posts.every((post) => post.endsWith('.')), 'cut at sentence ends')
  assert.equal(posts.join(' '), text)
  assert.deepEqual(resolvePost(written(text), 'twitter').posts, posts)
  assert.deepEqual(resolvePost(written(text), 'linkedin').posts, [text])
})

test('short text stays exactly as written', () => {
  assert.deepEqual(splitThread('  two\n\nlines  '), ['  two\n\nlines  '])
  assert.deepEqual(splitThread(''), [''])
})

test('a link is never cut, and unbroken or double-width text still fits', () => {
  const link = `https://example.com/${'a'.repeat(300)}`
  const posts = splitThread(`${'word '.repeat(60)}${link} ${'more '.repeat(40)}`)
  assert.equal(posts.filter((post) => post.includes(link)).length, 1)
  assert.ok(posts.every((post) => postLength('twitter', post) <= 280))
  for (const text of ['x'.repeat(900), '漢'.repeat(400), '👍🏽'.repeat(200)]) {
    const parts = splitThread(text)
    assert.ok(parts.every((part) => postLength('twitter', part) <= 280))
    assert.equal(parts.join(''), text)
  }
})

test('requirements per network for text and media', () => {
  assert.deepEqual(problemsFor('instagram', ['caption'], null), ['Instagram posts need a JPEG image or a video.'])
  assert.deepEqual(problemsFor('instagram', [''], jpeg), [])
  assert.deepEqual(problemsFor('linkedin', [''], null), ['LinkedIn posts need some text.'])
  assert.deepEqual(problemsFor('linkedin', ['a', 'b'], null), ['LinkedIn does not support reply threads.'])
  assert.deepEqual(problemsFor('twitter', ['a', ''], null), ['X reply 1 is empty.'])
  assert.match(problemsFor('instagram', ['#a '.repeat(31)], jpeg)[0], /30 hashtags/)
  assert.deepEqual(problemsFor('linkedin', ['a'], video), [])
  assert.match(problemsFor('linkedin', ['a'], { ...video, type: 'video/quicktime' })[0], /MP4 videos only/)
  assert.match(problemsFor('linkedin', ['a'], { ...video, duration: 2 })[0], /3 s to 30 min/)
  assert.match(problemsFor('instagram', ['a'], { ...video, bytes: 400 * 1024 * 1024 })[0], /under 300 MB/)
  assert.match(problemsFor('instagram', ['a'], { ...video, width: 3840, height: 2160 })[0], /1920 pixels/)
  assert.match(problemsFor('instagram', ['a'], { ...jpeg, width: 1080, height: 1920 })[0], /between 1:1.25 and 1.91:1/)
  assert.deepEqual(problemsFor('instagram', ['a'], { ...jpeg, width: 1200, height: 628 }), [])
  assert.match(problemsFor('instagram', ['a'], { ...jpeg, type: 'image/png' })[0], /JPEG images only/)
})

test('a draft keeps its versions and sends each network its own', () => {
  let state = { ...written('Base'), media: jpeg }
  state = setPlatformPosts(state, 'twitter', ['One', 'Two'])
  state = setPlatformMedia(state, 'linkedin', null)
  const fields = toDraftFields(state)
  assert.deepEqual(fields, {
    content: 'Base',
    media_asset_id: 'a1',
    media_items: [{ asset_id: 'a1' }],
    variants: { linkedin: { media_asset_id: null, media_items: [] }, twitter: { content: 'One', replies: ['Two'] } },
  })
  assert.deepEqual(fileIdsIn(fields), ['a1'])
  const loaded = fromDraftFields(fields, new Map([['a1', jpeg]]))
  assert.deepEqual(loaded, state)
  assert.deepEqual(toSentVersions(loaded, ['twitter', 'linkedin', 'facebook']), {
    twitter: { content: 'One', replies: ['Two'], media_asset_id: 'a1', media_items: [{ asset_id: 'a1' }] },
    linkedin: { content: 'Base', replies: [], media_asset_id: null, media_items: [] },
    facebook: { content: 'Base', replies: [], media_asset_id: 'a1', media_items: [{ asset_id: 'a1' }] },
  })
})

test('a file that is gone leaves its network following the original', () => {
  const loaded = fromDraftFields({ content: 'x', media_asset_id: 'gone', variants: { instagram: { media_asset_id: 'gone2' } } }, new Map())
  assert.equal(loaded.media, null)
  assert.equal(resolvePost(loaded, 'instagram').customMedia, false)
})

// ── Sizes of a merged video ──

const wide = { id: 'w', name: 'wide.mp4', main: true, type: 'video/mp4', bytes: 3_000_000, width: 1920, height: 1080, duration: 12 }
const square = { id: 's', name: 'square.mp4', type: 'video/mp4', bytes: 2_000_000, width: 1080, height: 1080, duration: 12 }
const tall = { id: 't', name: 'tall.mp4', type: 'video/mp4', bytes: 1_000_000, width: 1080, height: 1920, duration: 12 }
const merged = { ...wide, sizes: [wide, square, tall] }
const sentIds = (state, platforms) => Object.fromEntries(Object.entries(toSentVersions(state, platforms)).map(([p, v]) => [p, v.media_asset_id]))

test('each network gets the size of a merged video that fits it best', () => {
  const state = { ...written('Launch'), media: merged }
  assert.deepEqual(sentIds(state, ['linkedin', 'instagram', 'youtube', 'twitter']), { linkedin: 's', instagram: 't', youtube: 'w', twitter: 'w' })
  assert.equal(resolvePost(state, 'instagram').sizeChoice, 'best_fit')
  assert.equal(resolvePost(state, 'instagram').media.height, 1920)
})

test('a size chosen on the original goes everywhere, and a network can choose its own', () => {
  let state = setOriginalSize({ ...written('Launch'), media: merged }, 's')
  assert.equal(state.fitSizes, false)
  assert.deepEqual(sentIds(state, ['instagram', 'youtube']), { instagram: 's', youtube: 's' })

  state = setPlatformSize(state, 'instagram', 't')
  assert.equal(resolvePost(state, 'instagram').sizeChoice, 'chosen')
  assert.deepEqual(sentIds(state, ['instagram', 'youtube']), { instagram: 't', youtube: 's' })

  state = setPlatformSize(state, 'instagram', null)
  assert.equal(resolvePost(state, 'instagram').sizeChoice, 'original')

  state = setOriginalSize(state, null)
  assert.equal(state.media.id, 'w')
  assert.deepEqual(sentIds(state, ['instagram', 'linkedin']), { instagram: 't', linkedin: 's' })
})

test('the requirement rows check the size a network gets', () => {
  const huge = { ...tall, id: 'h', width: 2160, height: 3840 }
  const state = setPlatformSize({ ...written('Launch'), media: { ...wide, sizes: [wide, huge] } }, 'instagram', 'h')
  const { posts, media } = resolvePost(state, 'instagram')
  assert.match(problemsFor('instagram', posts, media).join(), /1920 pixels wide at most/)
})

test('a draft keeps the size choices of a merged video', () => {
  const state = setPlatformSize(setOriginalSize({ ...written('Launch'), media: merged }, 's'), 'instagram', 't')
  const fields = toDraftFields(state)
  assert.deepEqual(fields, { content: 'Launch', media_asset_id: 's', media_items: [{ asset_id: 's' }], fit_media_sizes: false, variants: { instagram: { size_asset_id: 't' } } })
  const loaded = fromDraftFields(fields, new Map([['s', { ...merged, ...square, sizes: merged.sizes }]]))
  assert.deepEqual(sentIds(loaded, ['instagram', 'youtube']), { instagram: 't', youtube: 's' })
  assert.equal(toDraftFields({ ...written('Plain'), media: jpeg }).fit_media_sizes, undefined)
})

test('a size that belongs to another video is ignored', () => {
  const state = setPlatformSize({ ...written('Launch'), media: merged }, 'linkedin', 'elsewhere')
  assert.equal(sentIds(state, ['linkedin']).linkedin, 's')
})

// ── Several images ──

const photo = (n, extra = {}) => ({ ...jpeg, id: `p${n}`, name: `photo-${n}.jpg`, ...extra })
const gallery = (count) => Array.from({ length: count }, (_, i) => photo(i + 1))

test('several images go out in order, with each description where the network takes one', () => {
  const files = [photo(1, { alt: 'First' }), photo(2), photo(3, { alt: 'Third' })]
  const state = withFiles(written('Gallery'), files)
  assert.deepEqual(filesOf(state).map((file) => file.id), ['p1', 'p2', 'p3'])
  assert.deepEqual(resolvePost(state, 'instagram').files.map((file) => file.id), ['p1', 'p2', 'p3'])
  const sent = toSentVersions(state, ['linkedin', 'youtube'])
  assert.deepEqual(sent.linkedin.media_items, [{ asset_id: 'p1', alt_text: 'First' }, { asset_id: 'p2' }, { asset_id: 'p3', alt_text: 'Third' }])
  assert.equal(sent.linkedin.media_asset_id, 'p1')
  assert.deepEqual(sent.youtube.media_items, [{ asset_id: 'p1' }, { asset_id: 'p2' }, { asset_id: 'p3' }])
  const reordered = withFiles(state, [files[2], files[0], files[1]])
  assert.deepEqual(toSentVersions(reordered, ['facebook']).facebook.media_items.map((item) => item.asset_id), ['p3', 'p1', 'p2'])
  assert.deepEqual(withFiles(reordered, []), { ...written('Gallery'), media: null })
})

test('each network says when a post has more images than it takes', () => {
  assert.deepEqual(problemsFor('bluesky', ['x'], gallery(4)), [])
  assert.deepEqual(problemsFor('bluesky', ['x'], gallery(5)), ['Bluesky takes up to 4 images in one post; this post has 5.'])
  assert.deepEqual(problemsFor('facebook', ['x'], gallery(11)), ['Facebook takes up to 10 images in one post; this post has 11.'])
  assert.deepEqual(problemsFor('linkedin', ['x'], gallery(20)), [])
  assert.match(problemsFor('linkedin', ['x'], gallery(21))[0], /up to 20 images/)
  assert.deepEqual(problemsFor('youtube', ['x'], gallery(2)), ['YouTube takes one video, not several files.'])
})

test('a video goes alone, and each image is checked for the network', () => {
  assert.deepEqual(problemsFor('twitter', ['x'], [jpeg, video]), ['A video goes alone. Post several images, or one video.'])
  assert.deepEqual(problemsFor('instagram', ['x'], [photo(1), photo(2, { type: 'image/png' })]), ['Image 2: Instagram accepts JPEG images only.'])
  const ok = requirementsFor('instagram', ['x'], [photo(1, { alt: 'A' }), photo(2)]).find((row) => row.label === 'Images')
  assert.equal(ok.status, 'ok')
  assert.match(ok.detail, /2 images, sent in this order as a carousel\. 1 of 2 described\./)
})

test('a draft keeps several images, their descriptions and a network\'s own list', () => {
  let state = withFiles(written('Gallery'), [photo(1, { alt: 'One' }), photo(2), photo(3)])
  state = setPlatformFiles(state, 'bluesky', [photo(3), photo(1, { alt: 'One' })])
  const fields = toDraftFields(state)
  assert.deepEqual(fields.media_items, [{ asset_id: 'p1', alt_text: 'One' }, { asset_id: 'p2' }, { asset_id: 'p3' }])
  assert.deepEqual(fields.variants.bluesky, { media_asset_id: 'p3', media_items: [{ asset_id: 'p3' }, { asset_id: 'p1', alt_text: 'One' }] })
  assert.deepEqual(fileIdsIn(fields).sort(), ['p1', 'p2', 'p3'])
  const files = new Map(gallery(3).map((file) => [file.id, file]))
  assert.deepEqual(fromDraftFields(fields, files), state)
  assert.deepEqual(toSentVersions(state, ['bluesky']).bluesky.media_items.map((item) => item.asset_id), ['p3', 'p1'])
  assert.deepEqual(toSentVersions(followOriginal(state, 'bluesky'), ['bluesky']).bluesky.media_items.length, 3)
})

test('an image removed from the Library drops out of the list, and the rest keep their order', () => {
  const loaded = fromDraftFields({ content: 'x', media_items: [{ asset_id: 'p1' }, { asset_id: 'gone' }, { asset_id: 'p3' }] }, new Map(gallery(3).map((file) => [file.id, file])))
  assert.deepEqual(filesOf(loaded).map((file) => file.id), ['p1', 'p3'])
})
