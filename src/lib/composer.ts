// One original post, copied to every network until a network gets a version of
// its own. Editing a version never changes the original or another network.
import type { SocialPlatform } from '@/types'
import { PLATFORM_NAMES, PLATFORM_TEXT_LIMITS, graphemes, postLength } from './social.ts'
import { parseMentions, renderMentions, untaggedMentions } from './mentions.ts'
import { countedText, knownShortLinkSettings, linkPlan, linksIn, type LinkChoice } from './shortLinks.ts'
import { bestFit, type MediaSize } from './mediaSizes.ts'

export const COMPOSER_PLATFORMS: SocialPlatform[] = ['linkedin', 'twitter', 'facebook', 'instagram', 'threads', 'bluesky', 'youtube']
export const MAX_THREAD_REPLIES = 24

export interface ComposerMedia {
  id: string
  name: string
  /** MIME type. Unknown when only the file's id is to hand. */
  type?: string
  bytes?: number
  url?: string
  width?: number
  height?: number
  /** Seconds, for a video. */
  duration?: number
  /** Every size of a merged video, main first. Absent for a file with one size. */
  sizes?: MediaSize[]
  /** Describes an image for people using screen readers. */
  alt?: string
}

/** What one network changes. A field that is absent follows the original. */
export interface Version {
  title?: string
  thumbnail?: ComposerMedia | null
  visibility?: 'private' | 'unlisted' | 'public'
  made_for_kids?: boolean
  text?: string
  /** X only: the posts replying under the first, in order. Set with text. */
  replies?: string[]
  /** This network's first file; set with more. */
  media?: ComposerMedia | null
  /** This network's images after the first, in order. */
  more?: ComposerMedia[]
  /** Which size of a merged video this network gets, by id. Absent follows the original. */
  size?: string
}

export interface ComposerState {
  text: string
  /** The first file. */
  media: ComposerMedia | null
  /** Images after the first, in order. A video always goes alone. */
  more?: ComposerMedia[]
  /**
   * For a merged video: false sends the original's size to every network that
   * did not choose one. Absent or true sends each network its best fit.
   */
  fitSizes?: boolean
  versions: Partial<Record<SocialPlatform, Version>>
  /** Short links for the whole post: on or off, and links left long. */
  links?: LinkChoice
}

export const emptyComposer = (): ComposerState => ({ text: '', media: null, versions: {} })

export interface ResolvedPost {
  /** One post, or the posts of an X thread. */
  posts: string[]
  /** The first file. */
  media: ComposerMedia | null
  /** Every file, in order, the first at the size this network gets. */
  files: ComposerMedia[]
  customText: boolean
  customMedia: boolean
  /** How the size of a merged video was chosen; absent for a file with one size. */
  sizeChoice?: 'chosen' | 'best_fit' | 'original'
}

const hasSizes = (media: ComposerMedia | null | undefined): media is ComposerMedia & { sizes: MediaSize[] } =>
  !!media?.sizes && media.sizes.length > 1

/** The same merged video at another of its sizes. */
export function atSize(media: ComposerMedia, size: MediaSize): ComposerMedia {
  return {
    id: size.id, name: size.name ?? media.name, type: size.type, bytes: size.bytes, url: size.url,
    width: size.width, height: size.height, duration: size.duration, sizes: media.sizes,
    ...(media.alt && { alt: media.alt }),
  }
}

/** The size of a merged video this network gets: its own choice, else the best fit or the original's. */
function sizedMedia(state: ComposerState, platform: SocialPlatform, media: ComposerMedia | null): Pick<ResolvedPost, 'media' | 'sizeChoice'> {
  if (!hasSizes(media)) return { media }
  const chosen = media.sizes.find((size) => size.id === state.versions[platform]?.size)
  if (chosen) return { media: atSize(media, chosen), sizeChoice: 'chosen' }
  const fit = state.fitSizes !== false && bestFit(platform, media.sizes)
  if (fit) return { media: atSize(media, fit), sizeChoice: 'best_fit' }
  return { media, sizeChoice: 'original' }
}

// ── Several images ──
// Limits as in Social::MediaRules::MAX_IMAGES, from each network's API docs.
export const MAX_IMAGES: Record<SocialPlatform, number> = {
  linkedin: 20, twitter: 20, facebook: 10, instagram: 20, threads: 20, bluesky: 4, youtube: 0,
}
export const MAX_FILES = Math.max(...Object.values(MAX_IMAGES))
/** Networks that take a description for each image. */
export const ALT_TEXT_PLATFORMS: SocialPlatform[] = ['linkedin', 'twitter', 'facebook', 'instagram', 'threads', 'bluesky']

const isVideo = (media: ComposerMedia | null | undefined) => !!media?.type?.startsWith('video/')

/** The original's files, in order. */
export function filesOf(state: Pick<ComposerState, 'media' | 'more'>): ComposerMedia[] {
  return state.media ? [state.media, ...(state.more ?? [])] : []
}

/** The original with these files, the first in media. */
export function withFiles(state: ComposerState, files: ComposerMedia[]): ComposerState {
  const [media = null, ...more] = files
  const next: ComposerState = { ...state, media }
  if (more.length) next.more = more
  else delete next.more
  return next
}

/** This network's own files, or undefined while it follows the original. */
export function ownFiles(own: Version | undefined): ComposerMedia[] | undefined {
  if (!own || own.media === undefined) return undefined
  return own.media ? [own.media, ...(own.more ?? [])] : []
}

/** What this network would receive. */
export function resolvePost(state: ComposerState, platform: SocialPlatform): ResolvedPost {
  const own = state.versions[platform] ?? {}
  const customText = own.text !== undefined
  const customMedia = own.media !== undefined
  const posts = customText
    ? [own.text as string, ...(own.replies ?? [])]
    : platform === 'twitter' ? splitThread(state.text) : [state.text]
  const files = ownFiles(own) ?? filesOf(state)
  const sized = sizedMedia(state, platform, files[0] ?? null)
  return { posts, ...sized, files: sized.media ? [sized.media, ...files.slice(1)] : [], customText, customMedia }
}

/** Chooses one size of the original's merged video for every network, or best fit when size is null. */
export function setOriginalSize(state: ComposerState, sizeId: string | null): ComposerState {
  const media = state.media
  if (!hasSizes(media)) return state
  if (sizeId === null) {
    const main = media.sizes[0] as MediaSize
    return { ...state, media: atSize(media, main), fitSizes: true }
  }
  const size = media.sizes.find((item) => item.id === sizeId)
  return size ? { ...state, media: atSize(media, size), fitSizes: false } : state
}

/** Chooses one size for this network, or follows the original again when sizeId is null. */
export function setPlatformSize(state: ComposerState, platform: SocialPlatform, sizeId: string | null): ComposerState {
  return { ...state, versions: { ...state.versions, [platform]: { ...state.versions[platform], size: sizeId ?? undefined } } }
}

export function isCustomized(state: ComposerState, platform: SocialPlatform): boolean {
  const own = state.versions[platform]
  return !!own && Object.values(own).some((v) => v !== undefined)
}

export function setPlatformPosts(state: ComposerState, platform: SocialPlatform, posts: string[]): ComposerState {
  const [text = '', ...replies] = posts
  return {
    ...state,
    versions: { ...state.versions, [platform]: { ...state.versions[platform], text, replies } },
  }
}

export function setPlatformMedia(state: ComposerState, platform: SocialPlatform, media: ComposerMedia | null): ComposerState {
  const own = { ...state.versions[platform], media }
  delete own.more
  return { ...state, versions: { ...state.versions, [platform]: own } }
}

/** Gives this network its own files, in order. */
export function setPlatformFiles(state: ComposerState, platform: SocialPlatform, files: ComposerMedia[]): ComposerState {
  const [media = null, ...more] = files
  const own: Version = { ...state.versions[platform], media }
  if (more.length) own.more = more
  else delete own.more
  return { ...state, versions: { ...state.versions, [platform]: own } }
}

export function followOriginal(state: ComposerState, platform: SocialPlatform): ComposerState {
  const versions = { ...state.versions }
  delete versions[platform]
  return { ...state, versions }
}

/** Whether there is any writing worth saving as a draft. */
export function hasText(state: ComposerState): boolean {
  return !!state.versions.youtube && isCustomized(state, 'youtube') || !!state.text.trim() || Object.values(state.versions).some((own) => !!own?.text?.trim())
}

// ── X threads ──

// Length as X counts it, with each tag written as X will show it.
const xLength = (text: string) => postLength('twitter', renderMentions('twitter', text))
const fits = (text: string, limit: number) => xLength(text.trimEnd()) <= limit
// A break never falls inside a tag's token.
const insideTag = (text: string, at: number) => parseMentions(text).some((m) => at > m.start && at < m.end)

/** The last place matched by pattern that leaves a first post within the limit. */
function lastBreak(text: string, pattern: RegExp, limit: number, atLeast: number): number {
  let found = 0
  for (const match of text.matchAll(pattern)) {
    const end = match.index + match[0].length
    if (insideTag(text, match.index)) continue
    if (!fits(text.slice(0, end), limit)) break
    if (xLength(text.slice(0, end).trimEnd()) >= atLeast) found = end
  }
  return found
}

function hardBreak(text: string, limit: number): number {
  // Each tag is one piece, like a grapheme.
  const pieces: string[] = []
  let last = 0
  for (const m of parseMentions(text)) {
    pieces.push(...graphemes(text.slice(last, m.start)), text.slice(m.start, m.end))
    last = m.end
  }
  pieces.push(...graphemes(text.slice(last)))
  let end = 0
  for (const piece of pieces) {
    if (end > 0 && !fits(text.slice(0, end + piece.length), limit)) break
    end += piece.length
  }
  return end
}

/**
 * Cuts long text into the posts of a thread, preferring the end of a paragraph,
 * then of a sentence, then of a word. Text that already fits is left as it is.
 */
export function splitThread(text: string, limit = PLATFORM_TEXT_LIMITS.twitter): string[] {
  if (xLength(text) <= limit) return [text]

  const posts: string[] = []
  let rest = text.trim()
  while (xLength(rest) > limit) {
    const cut =
      lastBreak(rest, /\n[^\S\n]*\n\s*/g, limit, limit / 2) ||
      lastBreak(rest, /[.!?…]["'”’)\]]*\s+/g, limit, limit / 3) ||
      lastBreak(rest, /\s+/g, limit, 1) ||
      hardBreak(rest, limit)
    posts.push(rest.slice(0, cut).trimEnd())
    rest = rest.slice(cut).trimStart()
  }
  if (rest) posts.push(rest)
  return posts
}

// ── What each network accepts ──
// The API enforces the text, file type and file size rules again
// (app/services/social/post_rules.rb). Length and shape of a picture or video
// are only checked here, where the file can be read.

const MB = 1024 * 1024

interface ImageRule { types: string[]; maxBytes: number; aspect?: [number, number] }
interface VideoRule {
  types: string[]
  maxBytes: number
  minBytes?: number
  duration?: [number, number]
  aspect?: [number, number]
  maxWidth?: number
}

const COMMON_IMAGES = ['image/jpeg', 'image/png', 'image/gif']
const MP4_OR_MOV = ['video/mp4', 'video/quicktime']

export const MEDIA_RULES: Record<SocialPlatform, { image: ImageRule; video: VideoRule }> = {
  linkedin: {
    image: { types: COMMON_IMAGES, maxBytes: 10 * MB },
    video: { types: ['video/mp4'], maxBytes: 500 * MB, minBytes: 75 * 1024, duration: [3, 30 * 60] },
  },
  twitter: {
    image: { types: [...COMMON_IMAGES, 'image/webp'], maxBytes: 5 * MB },
    video: { types: MP4_OR_MOV, maxBytes: 500 * MB, duration: [0.5, 20 * 60], aspect: [1 / 3, 3] },
  },
  facebook: {
    image: { types: COMMON_IMAGES, maxBytes: 10 * MB },
    video: { types: MP4_OR_MOV, maxBytes: 500 * MB },
  },
  youtube: {
    image: { types: [], maxBytes: 0 }, video: { types: MP4_OR_MOV, maxBytes: 500 * MB },
  },
  bluesky: {
    image: { types: ['image/jpeg', 'image/png', 'image/webp'], maxBytes: 1_000_000 },
    // 300 MB is the embed's own limit. Ten minutes is as Bluesky's video service is reported to allow; it
    // is not on a Bluesky docs page, and the service refuses a longer video with its own message.
    video: { types: ['video/mp4'], maxBytes: 300 * MB, duration: [0.1, 10 * 60] },
  },
  threads: {
    image: { types: ['image/jpeg', 'image/png'], maxBytes: 8 * MB },
    // Threads takes 1 GB; 500 MB is the most Olli sends anywhere.
    video: { types: MP4_OR_MOV, maxBytes: 500 * MB, duration: [0.1, 5 * 60], aspect: [0.01, 10], maxWidth: 1920 },
  },
  instagram: {
    image: { types: ['image/jpeg'], maxBytes: 8 * MB, aspect: [4 / 5, 1.91] },
    video: { types: MP4_OR_MOV, maxBytes: 300 * MB, duration: [3, 15 * 60], aspect: [0.01, 10], maxWidth: 1920 },
  },
}

export const MAX_UPLOAD_BYTES = 500 * MB

export interface Requirement {
  label: 'Text' | 'Thread' | 'Image' | 'Images' | 'Video' | 'Media' | 'Tags' | 'Links'
  status: 'ok' | 'problem' | 'note'
  detail: string
}

export function formatType(type: string): string {
  return type === 'video/quicktime' ? 'MOV' : (type.split('/')[1] ?? type).toUpperCase()
}

export function formatBytes(bytes: number): string {
  return bytes >= MB ? `${(bytes / MB).toFixed(1)} MB` : `${Math.max(1, Math.round(bytes / 1024))} KB`
}

export function formatDuration(seconds: number): string {
  if (seconds < 60) return `${Number(seconds.toFixed(1))} s`
  const whole = Math.round(seconds)
  return whole % 60 ? `${Math.floor(whole / 60)} min ${whole % 60} s` : `${whole / 60} min`
}

/** The line the Free plan adds to the end of every post (Social::Signoff). */
export const OLLI_SIGNOFF = 'Posted via Olli Social'

/** A post's text as it goes out on a plan that signs posts. */
export function signText(text: string): string {
  const body = text.trimEnd()
  if (body.endsWith(OLLI_SIGNOFF)) return body
  return body ? `${body}\n\n${OLLI_SIGNOFF}` : OLLI_SIGNOFF
}

function textProblems(platform: SocialPlatform, posts: string[], media: ComposerMedia | null): string[] {
  const name = PLATFORM_NAMES[platform]
  const limit = PLATFORM_TEXT_LIMITS[platform]
  const [first = '', ...replies] = posts
  const problems: string[] = []

  if (platform === 'youtube' && /[<>]/.test(first)) problems.push('YouTube descriptions cannot contain angle brackets.')
  if (platform !== 'youtube' && platform !== 'instagram' && !(['bluesky', 'threads'].includes(platform) && media) && !first.trim()) problems.push(`${name} posts need some text.`)
  if (platform === 'bluesky' && new TextEncoder().encode(first).length > 3000) problems.push('Bluesky allows 3,000 UTF-8 bytes per post.')
  const length = postLength(platform, first)
  if (length > limit) problems.push(`${name} allows ${limit} characters; this post has ${length}.`)

  if (platform === 'instagram') {
    const hashtags = first.match(/(?<![\p{L}\p{N}_])#[\p{L}\p{N}_]+/gu)?.length ?? 0
    const mentions = first.match(/(?<![\p{L}\p{N}_])@[\p{L}\p{N}_.]+/gu)?.length ?? 0
    if (hashtags > 30) problems.push(`Instagram allows 30 hashtags; this post has ${hashtags}.`)
    if (mentions > 20) problems.push(`Instagram allows 20 mentions; this post has ${mentions}.`)
  }

  if (replies.length > 0 && platform !== 'twitter') problems.push(`${name} does not support reply threads.`)
  if (replies.length > MAX_THREAD_REPLIES) problems.push(`A thread holds at most ${MAX_THREAD_REPLIES} replies.`)
  replies.forEach((reply, index) => {
    if (!reply.trim()) problems.push(`${name} reply ${index + 1} is empty.`)
    const size = postLength(platform, reply)
    if (size > limit) problems.push(`${name} reply ${index + 1} allows ${limit} characters; it has ${size}.`)
  })
  return problems
}

function textRequirements(platform: SocialPlatform, posts: string[], media: ComposerMedia | null, signoff: boolean): Requirement[] {
  const thread = posts.length > 1
  const label = thread ? 'Thread' : 'Text'
  const problems = textProblems(platform, posts, media)
  const signed = signoff ? [signText(posts[0] ?? ''), ...posts.slice(1)] : posts
  // Only the line can add a problem: a length the text alone already breaks.
  if (signoff && textProblems(platform, signed, media).length > problems.length) {
    problems.push(`The Free plan adds “${OLLI_SIGNOFF}” to every post, which makes this ${PLATFORM_NAMES[platform]} post too long. Shorten it, or upgrade to the Team plan to remove the line.`)
  }
  if (problems.length) return problems.map((detail) => ({ label, status: 'problem', detail }))

  const limit = PLATFORM_TEXT_LIMITS[platform].toLocaleString('en-US')
  const detail = thread
    ? `${posts.length} posts, sent as a post and ${posts.length - 1} ${posts.length === 2 ? 'reply' : 'replies'}.`
    : `${postLength(platform, signed[0] ?? '').toLocaleString('en-US')} of ${limit} characters${signoff ? `, including “${OLLI_SIGNOFF}”` : ''}.`
  return [{ label, status: 'ok', detail }]
}

const outside = (value: number, [low, high]: [number, number]) => value < low - 0.005 || value > high + 0.005

const ratio = (value: number) => (value >= 1 ? `${Number(value.toFixed(2))}:1` : `1:${Number((1 / value).toFixed(2))}`)

function mediaRequirements(platform: SocialPlatform, given: ComposerMedia | ComposerMedia[] | null): Requirement[] {
  const files = Array.isArray(given) ? given : given ? [given] : []
  return files.length > 1 ? listRequirements(platform, files) : fileRequirements(platform, files[0] ?? null)
}

/** Several files: images only, no more than the network takes, each one checked. */
function listRequirements(platform: SocialPlatform, files: ComposerMedia[]): Requirement[] {
  const name = PLATFORM_NAMES[platform]
  if (platform === 'youtube') return [{ label: 'Video', status: 'problem', detail: 'YouTube takes one video, not several files.' }]
  if (files.some(isVideo)) return [{ label: 'Media', status: 'problem', detail: 'A video goes alone. Post several images, or one video.' }]
  const limit = MAX_IMAGES[platform]
  if (files.length > limit) {
    return [{ label: 'Images', status: 'problem', detail: `${name} takes up to ${limit} images in one post; this post has ${files.length}.` }]
  }
  const problems = files.flatMap((file, index) =>
    fileRequirements(platform, file).filter((r) => r.status === 'problem').map((r) => `Image ${index + 1}: ${r.detail}`))
  if (problems.length) return problems.map((detail) => ({ label: 'Images', status: 'problem', detail }))
  const described = files.filter((file) => file.alt?.trim()).length
  return [{
    label: 'Images',
    status: 'ok',
    detail: `${files.length} images, sent in this order${platform === 'instagram' || platform === 'threads' ? ' as a carousel' : ''}. ${described} of ${files.length} described.`,
  }]
}

function fileRequirements(platform: SocialPlatform, media: ComposerMedia | null): Requirement[] {
  const name = PLATFORM_NAMES[platform]
  if (!media) {
    if (platform === 'youtube') return [{ label: 'Video', status: 'problem', detail: 'YouTube needs a video.' }]
    return platform === 'instagram'
      ? [{ label: 'Media', status: 'problem', detail: 'Instagram posts need a JPEG image or a video.' }]
      : [{ label: 'Media', status: 'ok', detail: 'Optional. Nothing attached.' }]
  }
  if (!media.type) return [{ label: 'Media', status: 'note', detail: 'Attached. It is checked when you publish.' }]

  const video = media.type.startsWith('video/')
  if (platform === 'youtube' && !video) return [{ label: 'Video', status: 'problem', detail: 'YouTube needs a video. The selected file is an image.' }]
  if (!video && !media.type.startsWith('image/')) {
    return [{ label: 'Media', status: 'problem', detail: `${name} takes an image or a video.` }]
  }

  const label = video ? 'Video' : 'Image'
  const noun = video ? 'videos' : 'images'
  const rule: ImageRule & Partial<VideoRule> = MEDIA_RULES[platform][video ? 'video' : 'image']
  const problems: string[] = []

  if (!rule.types.includes(media.type)) problems.push(`${name} accepts ${rule.types.map(formatType).join(', ')} ${noun} only.`)
  if (media.bytes !== undefined) {
    if (media.bytes > rule.maxBytes) problems.push(`${name} ${noun} must be under ${rule.maxBytes / MB} MB.`)
    if (rule.minBytes && media.bytes < rule.minBytes) problems.push(`${name} ${noun} must be at least ${rule.minBytes / 1024} KB.`)
  }
  if (rule.duration && media.duration !== undefined && outside(media.duration, rule.duration)) {
    const [low, high] = rule.duration
    problems.push(`${name} videos run ${formatDuration(low)} to ${formatDuration(high)}; this one is ${formatDuration(media.duration)}.`)
  }
  if (rule.aspect && media.width && media.height && outside(media.width / media.height, rule.aspect)) {
    const [low, high] = rule.aspect
    problems.push(`${name} ${noun} must be between ${ratio(low)} and ${ratio(high)}; this one is ${ratio(media.width / media.height)}.`)
  }
  if (rule.maxWidth && media.width && media.width > rule.maxWidth) {
    problems.push(`${name} videos can be ${rule.maxWidth} pixels wide at most; this one is ${media.width}.`)
  }
  if (problems.length) return problems.map((detail) => ({ label, status: 'problem', detail }))

  const facts = [
    formatType(media.type),
    media.bytes !== undefined && formatBytes(media.bytes),
    media.width && media.height && `${media.width}×${media.height}`,
    media.duration !== undefined && formatDuration(media.duration),
  ].filter(Boolean).join(', ')

  const unread = video && (media.duration === undefined || !media.width)
  return [{
    label,
    status: unread ? 'note' : 'ok',
    detail: unread ? `${facts}. This browser could not read its length or shape.` : `${facts}.`,
  }]
}

/**
 * posts: as stored, with tag tokens. They are checked as the network will
 * receive them: tags written for it, links it shortens at a short link's length,
 * and, when signoff (the plan signs posts), OLLI_SIGNOFF at the end.
 */
export function requirementsFor(platform: SocialPlatform, posts: string[], media: ComposerMedia | ComposerMedia[] | null, links?: LinkChoice, signoff = false): Requirement[] {
  const plan = linkPlan(knownShortLinkSettings(), links)
  const sent = posts.map((post) => renderMentions(platform, countedText(post, plan)))
  const first = Array.isArray(media) ? media[0] ?? null : media
  return [...textRequirements(platform, sent, first, signoff), ...tagRequirements(platform, posts), ...linkRequirements(posts, plan), ...mediaRequirements(platform, media)]
}

/** The length a network counts one post at. */
export function sentLength(platform: SocialPlatform, post: string, links?: LinkChoice, signoff = false): number {
  const sent = renderMentions(platform, countedText(post, linkPlan(knownShortLinkSettings(), links)))
  return postLength(platform, signoff ? signText(sent) : sent)
}

function linkRequirements(posts: string[], plan: ReturnType<typeof linkPlan>): Requirement[] {
  if (!plan.active) return []
  const short = linksIn(posts, plan).filter((link) => link.reason === null).length
  if (short === 0) return []
  return [{ label: 'Links', status: 'ok', detail: `${short} ${short === 1 ? 'link goes' : 'links go'} out as ${plan.host} short ${short === 1 ? 'link' : 'links'}, tagged with UTM.` }]
}

const TAGGED_BY_NAME: Partial<Record<SocialPlatform, string>> = {
  facebook: 'Facebook posts show tagged people by name; Facebook does not let apps tag them.',
  youtube: 'YouTube descriptions show tagged people by name.',
}

function tagRequirements(platform: SocialPlatform, posts: string[]): Requirement[] {
  if (!posts.some((post) => parseMentions(post).length > 0)) return []
  const byName = TAGGED_BY_NAME[platform]
  if (byName) return [{ label: 'Tags', status: 'note', detail: byName }]
  const untagged = [...new Set(posts.flatMap((post) => untaggedMentions(platform, post)))]
  if (untagged.length === 0) return [{ label: 'Tags', status: 'ok', detail: `Everyone mentioned is tagged on ${PLATFORM_NAMES[platform]}.` }]
  const names = untagged.join(', ')
  return [{
    label: 'Tags',
    status: 'note',
    detail: `${names} ${untagged.length === 1 ? 'has' : 'have'} no ${PLATFORM_NAMES[platform]} account saved, so ${untagged.length === 1 ? 'the name shows' : 'their names show'} as plain text.`,
  }]
}

export function problemsFor(platform: SocialPlatform, posts: string[], media: ComposerMedia | ComposerMedia[] | null, links?: LinkChoice, signoff = false): string[] {
  return requirementsFor(platform, posts, media, links, signoff).filter((r) => r.status === 'problem').map((r) => r.detail)
}

// ── Saving and sending ──

export interface StoredVersion {
  title?: string
  visibility?: Version['visibility']
  made_for_kids?: boolean
  thumbnail_asset_id?: string | null
  content?: string
  alt_text?: string
  replies?: string[]
  media_asset_id?: string | null
  media_items?: MediaItem[]
  size_asset_id?: string | null
}

/** One file of a post, as the API stores it. */
export interface MediaItem { asset_id: string; alt_text?: string }

export const toMediaItems = (files: ComposerMedia[]): MediaItem[] =>
  files.map((file) => (file.alt?.trim() ? { asset_id: file.id, alt_text: file.alt } : { asset_id: file.id }))

export type StoredVersions = Partial<Record<SocialPlatform, StoredVersion>>

export interface DraftFields {
  content: string
  media_asset_id: string | null
  media_items: MediaItem[]
  variants: StoredVersions
  link_settings?: LinkChoice
  /** Sent only while a merged video is attached; see ComposerState.fitSizes. */
  fit_media_sizes?: boolean
}

export function toDraftFields(state: ComposerState): DraftFields {
  const variants: StoredVersions = {}
  for (const platform of COMPOSER_PLATFORMS) {
    const own = state.versions[platform]
    if (!own || !isCustomized(state, platform)) continue
    variants[platform] = {
      ...(platform === 'youtube' && youtubeFields(own)),
      ...(own.text !== undefined && { content: own.text, replies: own.replies ?? [] }),
      ...(own.media !== undefined && { media_asset_id: own.media?.id ?? null, media_items: toMediaItems(ownFiles(own) ?? []) }),
      ...(own.size !== undefined && { size_asset_id: own.size }),
    }
  }
  const fields: DraftFields = { content: state.text, media_asset_id: state.media?.id ?? null, media_items: toMediaItems(filesOf(state)), variants, ...(state.links && { link_settings: state.links }) }
  const merged = hasSizes(state.media) || Object.values(state.versions).some((own) => hasSizes(own?.media))
  if (merged) fields.fit_media_sizes = state.fitSizes !== false
  return fields
}

/** media holds the files the draft names that still exist, by id. */
export function fromDraftFields(
  draft: { content: string | null; media_asset_id?: string | null; media_items?: MediaItem[] | null; variants?: StoredVersions | null; link_settings?: Partial<LinkChoice> | null; fit_media_sizes?: boolean },
  media: Map<string, ComposerMedia>
): ComposerState {
  // Files removed since are left out.
  const filesFor = (items: MediaItem[]) => items.flatMap((item) => {
    const file = media.get(item.asset_id)
    return file ? [item.alt_text ? { ...file, alt: item.alt_text } : file] : []
  })
  const shared = draft.media_items?.length
    ? filesFor(draft.media_items)
    : filesFor(draft.media_asset_id ? [{ asset_id: draft.media_asset_id }] : [])
  const versions: ComposerState['versions'] = {}
  for (const platform of COMPOSER_PLATFORMS) {
    const stored = draft.variants?.[platform]
    if (!stored) continue
    const own: Version = {}
    if (platform === 'youtube') {
      if (stored.title !== undefined) own.title = stored.title
      if (stored.visibility !== undefined) own.visibility = stored.visibility
      if (stored.made_for_kids !== undefined) own.made_for_kids = stored.made_for_kids
      if (stored.thumbnail_asset_id !== undefined) own.thumbnail = media.get(stored.thumbnail_asset_id ?? '') ?? null
    }
    if (stored.content !== undefined) Object.assign(own, { text: stored.content, replies: stored.replies ?? [] })
    if (stored.media_items !== undefined && (stored.media_items.length === 0 || filesFor(stored.media_items).length > 0)) {
      const [first = null, ...more] = filesFor(stored.media_items)
      own.media = first
      if (more.length) own.more = more
    } else if (stored.media_asset_id !== undefined) {
      const file = stored.media_asset_id ? media.get(stored.media_asset_id) : null
      // A file removed since leaves the network following the original again.
      if (file !== undefined) own.media = file
    }
    // An older draft described the image for one network: that network gets
    // its own copy of the files, the first described.
    if (stored.alt_text) {
      const files = ownFiles(own) ?? shared
      const [first, ...more] = files
      if (first && !first.alt) {
        own.media = { ...first, alt: stored.alt_text }
        if (more.length) own.more = more
      }
    }
    if (stored.size_asset_id) own.size = stored.size_asset_id
    versions[platform] = own
  }
  return {
    text: draft.content ?? '',
    media: shared[0] ?? null,
    ...(shared.length > 1 && { more: shared.slice(1) }),
    ...(draft.fit_media_sizes === false && { fitSizes: false }),
    versions,
    ...(draft.link_settings && {
      links: {
        ...(typeof draft.link_settings.shorten === 'boolean' && { shorten: draft.link_settings.shorten }),
        skip: draft.link_settings.skip ?? [],
        ...(draft.link_settings.utm && Object.keys(draft.link_settings.utm).length > 0 && { utm: draft.link_settings.utm }),
      },
    }),
  }
}

export function fileIdsIn(draft: { media_asset_id?: string | null; media_items?: MediaItem[] | null; variants?: StoredVersions | null }): string[] {
  const ids = [
    draft.media_asset_id, ...(draft.media_items ?? []).map((item) => item.asset_id),
    ...Object.values(draft.variants ?? {}).flatMap((v) => [v?.media_asset_id, v?.thumbnail_asset_id, ...(v?.media_items ?? []).map((item) => item.asset_id)]),
  ]
  return [...new Set(ids.filter((id): id is string => !!id))]
}

function youtubeFields(own: Version) {
  const { title, visibility, made_for_kids } = own
  return { title, visibility, made_for_kids, ...(own.thumbnail !== undefined && { thumbnail_asset_id: own.thumbnail?.id ?? null }) }
}

export function youtubeProblems(own: Version = {}): string[] {
  const errors = []
  if (!own.title?.trim() || [...own.title].length > 100 || /[<>]/.test(own.title)) errors.push('Enter a YouTube title of up to 100 characters without angle brackets.')
  if (typeof own.made_for_kids !== 'boolean') errors.push('Choose whether the video is made for kids.')
  if (own.thumbnail && ((!['image/jpeg', 'image/png'].includes(own.thumbnail.type ?? '')) || (own.thumbnail.bytes ?? 0) > 2 * MB)) errors.push('Choose a JPEG or PNG thumbnail up to 2 MB.')
  return errors
}

export interface SentVersion extends StoredVersion { content: string; replies: string[]; media_asset_id: string | null; media_items: MediaItem[] }

/** Each network's text and files as it gets them. Descriptions go only where the network takes them. */
export function toSentVersions(state: ComposerState, platforms: SocialPlatform[]): Partial<Record<SocialPlatform, SentVersion>> {
  const sent: Partial<Record<SocialPlatform, SentVersion>> = {}
  for (const platform of platforms) {
    const { posts, media, files } = resolvePost(state, platform)
    const [content = '', ...replies] = posts
    const described = ALT_TEXT_PLATFORMS.includes(platform) ? files.filter((file) => !isVideo(file)) : []
    const items = files.map((file) => (described.includes(file) && file.alt?.trim() ? { asset_id: file.id, alt_text: file.alt } : { asset_id: file.id }))
    sent[platform] = { ...(platform === 'youtube' && youtubeFields(state.versions.youtube ?? {})), content, replies, media_asset_id: media?.id ?? null, media_items: items }
  }
  return sent
}
