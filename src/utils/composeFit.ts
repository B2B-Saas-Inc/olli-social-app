// Whether a network's version fits its limit, shown beside Compose's text and
// updated as the person types (spec 5.3).
import { postLength } from '../lib/social.ts'
import type { SocialPlatform } from '../types/index.ts'

export interface Fit {
  /** "181 of 3,000", or "Thread of 3" for an X thread. */
  label: string
  /** How full the longest post is, 0 to 1. */
  ratio: number
  over: boolean
}

export function textFit(platform: SocialPlatform, posts: string[], limit: number): Fit {
  const lengths = (posts.length ? posts : ['']).map((post) => postLength(platform, post))
  const longest = Math.max(...lengths)
  const over = lengths.some((length) => length > limit)
  const ratio = limit > 0 ? Math.min(1, longest / limit) : 0
  if (lengths.length > 1) return { label: `Thread of ${lengths.length}`, ratio, over }
  return { label: `${longest.toLocaleString('en-US')} of ${limit.toLocaleString('en-US')}`, ratio, over }
}

/** What a network needs before it can take the post, or null. */
export function mediaNeed(platform: SocialPlatform, fileCount: number): string | null {
  if (fileCount > 0) return null
  if (platform === 'instagram') return 'Needs an image or video'
  if (platform === 'youtube') return 'Needs a video'
  return null
}
