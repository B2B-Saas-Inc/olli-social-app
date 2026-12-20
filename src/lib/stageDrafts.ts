// Several drafts, one per network (as the writer agents save them), staged in
// Compose as one post: the first network's text is the original and each other
// network gets its own version, with the company accounts on those networks
// chosen in Publish to.
import type { SocialPlatform } from '@/types'
import {
  COMPOSER_PLATFORMS, emptyComposer, setPlatformFiles, setPlatformPosts, splitThread, withFiles,
  type ComposerMedia, type ComposerState, type MediaItem,
} from './composer.ts'

export interface StagedDraft {
  id: string
  platform: string | null
  content: string
  /** The draft's files, as the API stores them. */
  media_asset_id?: string | null
  media_items?: MediaItem[] | null
}

/** A draft's files, in order, by Library id. */
export const stagedItems = (draft: StagedDraft): MediaItem[] =>
  draft.media_items?.length ? draft.media_items : draft.media_asset_id ? [{ asset_id: draft.media_asset_id }] : []

interface Account {
  id: string
  platform: string
  account_type?: string | null
}

const order = (platform: string | null) => {
  const index = COMPOSER_PLATFORMS.indexOf(platform as SocialPlatform)
  return index === -1 ? COMPOSER_PLATFORMS.length : index
}

/**
 * The drafts as one post. The draft that holds the original comes first in the result's ids.
 * media: the files the drafts name that still exist, by id. The original gets
 * the first draft's files; another network gets files of its own only when its
 * draft names different ones.
 */
export function stageDrafts(
  drafts: StagedDraft[], media: Map<string, ComposerMedia> = new Map(),
): { state: ComposerState; draftIds: string[]; platforms: SocialPlatform[] } {
  const filesOf = (draft: StagedDraft) => stagedItems(draft).flatMap((item) => {
    const file = media.get(item.asset_id)
    return file ? [item.alt_text ? { ...file, alt: item.alt_text } : file] : []
  })
  const sameFiles = (a: ComposerMedia[], b: ComposerMedia[]) => a.length === b.length && a.every((file, i) => file.id === b[i]?.id)

  const sorted = [...drafts].sort((a, b) => order(a.platform) - order(b.platform))
  const [first, ...rest] = sorted
  if (!first) return { state: emptyComposer(), draftIds: [], platforms: [] }

  const shared = filesOf(first)
  let state: ComposerState = withFiles({ ...emptyComposer(), text: first.content }, shared)
  const platforms: SocialPlatform[] = []
  if (first.platform && COMPOSER_PLATFORMS.includes(first.platform as SocialPlatform)) platforms.push(first.platform as SocialPlatform)
  for (const draft of rest) {
    const platform = draft.platform as SocialPlatform
    // A second draft for a network already staged, or one with no network, can't have a tab of its own.
    if (!COMPOSER_PLATFORMS.includes(platform) || platforms.includes(platform)) continue
    state = setPlatformPosts(state, platform, platform === 'twitter' ? splitThread(draft.content) : [draft.content])
    const own = filesOf(draft)
    if (own.length && !sameFiles(own, shared)) state = setPlatformFiles(state, platform, own)
    platforms.push(platform)
  }
  return { state, draftIds: sorted.map((draft) => draft.id), platforms }
}

/**
 * The company accounts (organization pages) on these networks, never personal
 * profiles. missing: the networks with no company account to choose.
 */
export function companyAccounts(accounts: Account[], platforms: string[], usable: (account: Account) => boolean = () => true) {
  const ids = accounts
    .filter((account) => platforms.includes(account.platform) && account.account_type === 'organization' && usable(account))
    .map((account) => account.id)
  const missing = platforms.filter((platform) => !accounts.some((account) => ids.includes(account.id) && account.platform === platform))
  return { ids, missing }
}
